import Foundation

/// Reads usage counters out of Claude Code session files. Only the fields declared below are ever decoded;
/// message content is skipped by the decoder and never leaves this function.
public enum ClaudeTranscriptParser {
    private struct Line: Decodable {
        struct Message: Decodable {
            let id: String?
            let model: String?
            let usage: Usage?
        }
        struct Usage: Decodable {
            struct CacheCreation: Decodable { let ephemeral_5m_input_tokens: Int?; let ephemeral_1h_input_tokens: Int? }
            let input_tokens: Int?
            let output_tokens: Int?
            let cache_creation_input_tokens: Int?
            let cache_read_input_tokens: Int?
            let cache_creation: CacheCreation?
        }
        let type: String?
        let timestamp: String?
        let sessionId: String?
        let requestId: String?
        let uuid: String?
        let message: Message?
    }
    private static let usageMarker = Data("\"usage\"".utf8)
    private static let assistantMarker = Data("\"assistant\"".utf8)

    public enum Outcome: Equatable, Sendable { case event(UsageEvent), ignored, malformed }

    public static func parse(_ data: Data, decoder: JSONDecoder = JSONDecoder()) -> Outcome {
        guard data.range(of: usageMarker) != nil, data.range(of: assistantMarker) != nil else { return .ignored }
        guard let line = try? decoder.decode(Line.self, from: data) else { return .malformed }
        guard line.type == "assistant", let message = line.message, let usage = message.usage,
              let model = message.model, !model.hasPrefix("<"),   // "<synthetic>" marks interrupted or local error turns
              let stamp = line.timestamp, let date = Timestamp.parse(stamp) else { return .ignored }
        guard let key = message.id.map({ $0 + "|" + (line.requestId ?? "") }) ?? line.requestId ?? line.uuid else { return .ignored }
        let write = usage.cache_creation_input_tokens ?? 0
        let write1h = min(write, usage.cache_creation?.ephemeral_1h_input_tokens ?? 0)
        let tokens = TokenCounts(input: usage.input_tokens ?? 0, output: usage.output_tokens ?? 0, cacheWrite5m: write - write1h,
                                 cacheWrite1h: write1h, cacheRead: usage.cache_read_input_tokens ?? 0)
        guard tokens.total > 0 else { return .ignored }
        return .event(UsageEvent(id: "claude|" + key, provider: .anthropic, source: .claudeTranscript, timestamp: date,
                                 model: ModelKey.canonical(model), sessionID: line.sessionId, tokens: tokens))
    }
}

public struct FileCursor: Codable, Hashable, Sendable {
    public var path: String
    public var offset: UInt64
    public var headLength: Int
    public var headHash: UInt64
}

/// Incremental reader: each pass only touches bytes written since the last one.
public struct TranscriptScanner: Sendable {
    public struct Result: Sendable {
        public var events: [UsageEvent] = []
        public var cursors: [String: FileCursor] = [:]
        public var filesSeen = 0, filesRead = 0, rotated = 0, malformed = 0
        public init() {}
    }
    public var root: URL
    public init(root: URL) { self.root = root }

    /// Honours CLAUDE_CONFIG_DIR, as Claude Code does.
    public static func defaultRoot(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        let base = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".claude")
        return base.appendingPathComponent("projects")
    }

    public func scan(cursors: [String: FileCursor] = [:], isCancelled: () -> Bool = { false }) -> Result {
        var result = Result()
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return result }
        let decoder = JSONDecoder()
        for case let url as URL in files {
            if isCancelled() { break }
            // Claude Code also sets aside "<id>.jsonl.superseded-<time>" copies; request IDs make reading them harmless.
            guard url.lastPathComponent.contains(".jsonl"), let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            result.filesSeen += 1
            let size = UInt64(values.fileSize ?? 0), path = url.path
            guard let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }

            var start: UInt64 = 0
            if let cursor = cursors[path] {
                let head = (try? handle.read(upToCount: cursor.headLength)) ?? Data()
                if size >= cursor.offset, head.count == cursor.headLength, StableHash.value(head) == cursor.headHash {
                    start = cursor.offset
                    if size == cursor.offset { result.cursors[path] = cursor; continue }
                } else { result.rotated += 1 }   // Replaced or truncated: read again, duplicates are dropped by ID.
            }
            result.filesRead += 1
            let end = Self.readLines(handle, from: start) { line in
                switch ClaudeTranscriptParser.parse(line, decoder: decoder) {
                case .event(let event): result.events.append(event)
                case .malformed: result.malformed += 1
                case .ignored: break
                }
            }
            try? handle.seek(toOffset: 0)
            let head = (try? handle.read(upToCount: Int(min(256, end)))) ?? Data()
            result.cursors[path] = FileCursor(path: path, offset: end, headLength: head.count, headHash: StableHash.value(head))
        }
        return result
    }

    /// Calls `body` for every complete line and returns the offset after the last newline, so a half-written
    /// final line (a session that is still running or was killed) is picked up whole next time.
    static func readLines(_ handle: FileHandle, from start: UInt64, body: (Data) -> Void) -> UInt64 {
        guard (try? handle.seek(toOffset: start)) != nil else { return start }
        var buffer = Data(), searched = 0, consumed = start
        while let chunk = withPool({ try? handle.read(upToCount: 1 << 20) }), !chunk.isEmpty {
            buffer.append(chunk)
            var lineStart = 0
            while let newline = buffer[(buffer.startIndex + max(lineStart, searched))...].firstIndex(of: 10) {
                let end = newline - buffer.startIndex
                if end > lineStart { body(buffer.subdata(in: (buffer.startIndex + lineStart)..<newline)) }
                lineStart = end + 1; searched = lineStart
            }
            consumed += UInt64(lineStart)
            buffer = lineStart < buffer.count ? buffer.subdata(in: (buffer.startIndex + lineStart)..<buffer.endIndex) : Data()
            searched = buffer.count
        }
        return consumed
    }

    private static func withPool<T>(_ work: () -> T) -> T {
        #if canImport(ObjectiveC)
        return autoreleasepool(invoking: work)
        #else
        return work()
        #endif
    }
}
