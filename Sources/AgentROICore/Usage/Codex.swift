import Foundation

/// Talks to the locally installed `codex app-server` over its documented JSON-RPC interface.
/// Codex signs in with its own credentials; this app never sees or reads them.
public struct CodexAppServer: Sendable {
    public struct Snapshot: Sendable { public var readings: [QuotaReading]; public var events: [UsageEvent]; public var planType: String? }
    public enum Failure: Error, Equatable, LocalizedError {
        case notInstalled, notSignedIn, noReply, rejected(String)
        public var errorDescription: String? {
            switch self {
            case .notInstalled: "Codex isn't installed in a known location. Choose the codex command in Settings → Connections."
            case .notSignedIn: "Codex isn't signed in with ChatGPT. Run codex login in Terminal, then sync again."
            case .noReply: "Codex didn't answer. Try again, or run codex once in Terminal to finish its setup."
            case .rejected(let message): "Codex replied: \(message)"
            }
        }
    }

    public static func locate(home: URL = FileManager.default.homeDirectoryForCurrentUser, extra: String? = nil) -> URL? {
        let candidates = [extra, "/opt/homebrew/bin/codex", "/usr/local/bin/codex", home.path + "/.local/bin/codex", home.path + "/.npm-global/bin/codex",
                          home.path + "/.volta/bin/codex", home.path + "/.bun/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    static let requests = [
        #"{"method":"initialize","id":0,"params":{"clientInfo":{"name":"agent_roi","title":"Agent ROI","version":"1.0.0"}}}"#,
        #"{"method":"initialized","params":{}}"#,
        #"{"method":"account/rateLimits/read","id":1}"#,
        #"{"method":"account/usage/read","id":2}"#,
    ]

    /// Collects replies, which can arrive in any order and mixed with notifications.
    struct Replies {
        private struct Window: Decodable { let usedPercent: Double?; let windowDurationMins: Int?; let resetsAt: Double? }
        private struct Bucket: Decodable { let primary: Window?; let secondary: Window?; let planType: String? }
        private struct Limits: Decodable { let rateLimits: Bucket?; let rateLimitsByLimitId: [String: Bucket]? }
        private struct Usage: Decodable { struct Day: Decodable { let startDate: String; let tokens: Int }; let dailyUsageBuckets: [Day]? }
        private struct Reply<T: Decodable>: Decodable { let result: T? }
        private struct Envelope: Decodable { struct Problem: Decodable { let message: String }; let id: Int?; let error: Problem? }

        var readings: [QuotaReading] = [], events: [UsageEvent] = [], planType: String?
        var answered: Set<Int> = [], problem: String?
        var isComplete: Bool { answered.isSuperset(of: [1, 2]) }

        mutating func consume(_ line: Data, now: Date) {
            let decoder = JSONDecoder()
            guard let envelope = try? decoder.decode(Envelope.self, from: line), let id = envelope.id else { return }
            answered.insert(id)
            if let error = envelope.error { problem = problem ?? error.message; return }
            if id == 1, let limits = (try? decoder.decode(Reply<Limits>.self, from: line))?.result {
                let bucket = limits.rateLimitsByLimitId?["codex"] ?? limits.rateLimits
                planType = bucket?.planType
                readings = [bucket?.primary, bucket?.secondary].compactMap { window in
                    guard let window, let used = window.usedPercent, let minutes = window.windowDurationMins else { return nil }
                    return QuotaReading(provider: .openAI, window: QuotaWindow(minutes: minutes), usedPercent: used,
                                        resetsAt: window.resetsAt.map { Date(timeIntervalSince1970: $0) }, observedAt: now)
                }
            }
            if id == 2, let usage = (try? decoder.decode(Reply<Usage>.self, from: line))?.result {
                // Codex reports one daily total with no input/output split, so it is stored as a total and flagged daily.
                events = (usage.dailyUsageBuckets ?? []).compactMap { day in
                    Timestamp.parse(day.startDate).map {
                        UsageEvent(id: "codex|\(day.startDate)", provider: .openAI, source: .codexAppServer, timestamp: $0, model: nil,
                                   tokens: TokenCounts(input: day.tokens), isDaily: true)
                    }
                }
            }
        }
    }

    public static func fetch(binary: URL, timeout: TimeInterval = 20, now: Date = Date()) async throws -> Snapshot {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(with: Result { try run(binary: binary, timeout: timeout, now: now) }) }
        }
    }

    private static func run(binary: URL, timeout: TimeInterval, now: Date) throws -> Snapshot {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = binary
        process.arguments = ["app-server"]
        // GUI apps start with a bare PATH; npm-installed codex needs node next to it.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = [binary.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", environment["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        process.environment = environment
        process.standardInput = input; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        // A command that exits early must end this sync, not the whole app.
        signal(SIGPIPE, SIG_IGN)
        do { try process.run() } catch { throw Failure.notInstalled }
        defer { try? input.fileHandleForWriting.close(); if process.isRunning { process.terminate() } }

        try? input.fileHandleForWriting.write(contentsOf: Data((requests.joined(separator: "\n") + "\n").utf8))
        var replies = Replies(), buffer = Data()
        let deadline = Date().addingTimeInterval(timeout)
        while !replies.isComplete {
            // Waits for data, but never past the deadline, even if something Codex started keeps the pipe open.
            var pipe = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pipe, 1, Int32(max(0, deadline.timeIntervalSinceNow) * 1_000))
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { break }
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 10) {
                replies.consume(buffer.subdata(in: buffer.startIndex..<newline), now: now)
                buffer = buffer.subdata(in: (newline + 1)..<buffer.endIndex)
            }
        }
        if replies.readings.isEmpty && replies.events.isEmpty {
            guard let problem = replies.problem else { if replies.isComplete { return Snapshot(readings: [], events: [], planType: nil) }; throw Failure.noReply }
            throw problem.contains("authentication") ? Failure.notSignedIn : Failure.rejected(problem)
        }
        return Snapshot(readings: replies.readings, events: replies.events, planType: replies.planType)
    }
}
