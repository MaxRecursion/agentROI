import Foundation

/// Extracts the documented `rate_limits` object from the JSON Claude Code pipes to a status line command.
/// Context-window figures in the same payload are snapshots, not consumption, and are ignored on purpose.
public enum RateLimitCapture {
    private struct Payload: Decodable {
        struct Window: Decodable { let used_percentage: Double?; let resets_at: Double? }
        struct Limits: Decodable { let five_hour: Window?; let seven_day: Window? }
        let rate_limits: Limits?
    }
    public static func readings(from data: Data, now: Date) -> [QuotaReading] {
        guard let limits = (try? JSONDecoder().decode(Payload.self, from: data))?.rate_limits else { return [] }
        return [(limits.five_hour, QuotaWindow.fiveHour), (limits.seven_day, .weekly)].compactMap { window, kind in
            guard let used = window?.used_percentage else { return nil }
            return QuotaReading(provider: .anthropic, window: kind, usedPercent: used,
                                resetsAt: window?.resets_at.map { Date(timeIntervalSince1970: $0) }, observedAt: now)
        }
    }
}

/// Small append-only log the status line helper writes and the app reads, so limits are captured while the app is closed.
public struct QuotaLog: Sendable {
    public var url: URL
    public init(url: URL) { self.url = url }

    public func read() -> [QuotaReading] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        return data.split(separator: 10).compactMap { try? decoder.decode(QuotaReading.self, from: $0) }
    }
    /// Records only changes, and keeps the newest half once the file passes 512 KB.
    public func append(_ readings: [QuotaReading]) throws {
        guard !readings.isEmpty else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existing = read()
        let fresh = readings.filter { new in
            guard let last = existing.last(where: { $0.provider == new.provider && $0.window == new.window }) else { return true }
            return abs(last.usedPercent - new.usedPercent) >= 0.5 || last.resetsAt != new.resetsAt || new.observedAt.timeIntervalSince(last.observedAt) > 900
        }
        guard !fresh.isEmpty else { return }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .secondsSince1970
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        let keep = size > 512 * 1_024 ? Array(existing.suffix(existing.count / 2)) : existing
        var data = Data()
        for reading in keep + fresh { data.append(try encoder.encode(reading)); data.append(10) }
        try data.write(to: url, options: .atomic)
    }
}

/// Replaces or removes one top-level key in a JSON document without touching a byte of anything else.
public enum JSONTopLevelEditor {
    public enum EditError: Error, LocalizedError {
        case notAnObject
        public var errorDescription: String? { "The file isn't a JSON object." }
    }
    private struct Member { var name: String, keyStart: Int, value: Range<Int>, comma: Int? }

    /// The exact text of a top-level value, formatting included.
    public static func value(of key: String, in text: String) throws -> String? {
        let b = Array(text.utf8)
        return try members(b).list.last { $0.name == key }.map { slice(b[$0.value]) }
    }

    /// Replaces, adds or (with nil) removes one top-level key. Every other byte stays as it was.
    public static func set(_ key: String, to value: String?, in text: String) throws -> String {
        let b = Array(text.utf8), (open, list) = try members(b)
        if let index = list.lastIndex(where: { $0.name == key }) {
            let member = list[index]
            if let value { return slice(b[..<member.value.lowerBound]) + value + slice(b[member.value.upperBound...]) }
            if let comma = member.comma {   // Drop the member with its trailing comma and the whitespace after it.
                var next = comma + 1
                while next < b.count, isSpace(b[next]) { next += 1 }
                return slice(b[..<member.keyStart]) + slice(b[next...])
            }
            return slice(b[..<(index > 0 ? list[index - 1].comma ?? member.keyStart : member.keyStart)]) + slice(b[member.value.upperBound...])
        }
        guard let value else { return text }
        let tail = slice(b[(open + 1)...]), startsOnNewLine = tail.hasPrefix("\n") || tail.hasPrefix("\r")
        let separator = list.isEmpty ? (startsOnNewLine ? "" : "\n") : (startsOnNewLine ? "," : ", ")
        return slice(b[...open]) + "\n  \"\(key)\": \(value)" + separator + tail
    }

    private static func members(_ b: [UInt8]) throws -> (open: Int, list: [Member]) {
        var i = 0, list: [Member] = []
        func skipSpace() { while i < b.count, isSpace(b[i]) { i += 1 } }
        func skipString() { i += 1; while i < b.count, b[i] != 34 { i += b[i] == 92 ? 2 : 1 }; i += 1 }
        func skipValue() {
            guard i < b.count else { return }
            if b[i] == 34 { skipString(); return }
            guard b[i] == 123 || b[i] == 91 else { while i < b.count, ![44, 125, 93].contains(b[i]), !isSpace(b[i]) { i += 1 }; return }
            var depth = 0
            while i < b.count {
                if b[i] == 34 { skipString(); continue }
                if b[i] == 123 || b[i] == 91 { depth += 1 } else if b[i] == 125 || b[i] == 93 { depth -= 1 }
                i += 1
                if depth == 0 { return }
            }
        }
        skipSpace()
        guard i < b.count, b[i] == 123 else { throw EditError.notAnObject }
        let open = i; i += 1
        while true {
            skipSpace()
            guard i < b.count else { throw EditError.notAnObject }
            if b[i] == 125 { return (open, list) }
            let keyStart = i
            guard b[i] == 34 else { throw EditError.notAnObject }
            skipString()
            let name = String(decoding: b[(keyStart + 1)..<max(keyStart + 1, min(b.count, i) - 1)], as: UTF8.self)
            skipSpace()
            guard i < b.count, b[i] == 58 else { throw EditError.notAnObject }
            i += 1; skipSpace()
            let start = i
            skipValue()
            guard i <= b.count else { throw EditError.notAnObject }
            let end = i
            skipSpace()
            let comma = i < b.count && b[i] == 44 ? i : nil
            list.append(Member(name: name, keyStart: keyStart, value: start..<end, comma: comma))
            guard let comma else { return (open, list) }
            i = comma + 1
        }
    }
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || (9...10).contains(byte) || byte == 13 }
    private static func slice(_ bytes: ArraySlice<UInt8>) -> String { String(decoding: bytes, as: UTF8.self) }
}

/// Opt-in, reversible hook into Claude Code's documented `statusLine` setting.
public struct StatusLineIntegration: Sendable {
    public enum Status: Equatable, Sendable { case off, on, replacedByAnotherTool, unreadable(String) }
    public enum IntegrationError: Error, LocalizedError {
        case unreadable, verificationFailed
        public var errorDescription: String? {
            switch self {
            case .unreadable: "Claude Code's settings.json isn't valid JSON, so nothing was changed. Fix the file and try again."
            case .verificationFailed: "The edited settings didn't match the original apart from statusLine, so nothing was saved."
            }
        }
    }
    /// What was there before, kept so "turn off" restores it exactly.
    public struct State: Codable, Sendable { public var originalStatusLine: String?; public var originalCommand: String?; public var installedCommand: String; public var installedHash: String?; public var fileExisted: Bool }

    public var settingsURL: URL, stateURL: URL, helperPath: String
    public init(settingsURL: URL, stateURL: URL, helperPath: String) { self.settingsURL = settingsURL; self.stateURL = stateURL; self.helperPath = helperPath }

    public var command: String { "'" + helperPath.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    public func loadState() -> State? { (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } }

    private func object(_ text: String) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] }
    private func currentCommand(_ root: [String: Any]) -> String? { (root["statusLine"] as? [String: Any])?["command"] as? String }

    public func status() -> Status {
        guard let state = loadState() else { return .off }
        guard let text = try? String(contentsOf: settingsURL, encoding: .utf8) else { return .off }
        guard let root = object(text) else { return .unreadable("settings.json isn't valid JSON") }
        return currentCommand(root) == state.installedCommand ? .on : .replacedByAnotherTool
    }

    public func install() throws {
        let existed = FileManager.default.fileExists(atPath: settingsURL.path)
        let original = existed ? try String(contentsOf: settingsURL, encoding: .utf8) : "{\n}\n"
        guard let root = object(original) else { throw IntegrationError.unreadable }
        if currentCommand(root) == command { return }

        // Keep padding, refreshInterval and any future fields; only the command changes.
        var line = root["statusLine"] as? [String: Any] ?? [:]
        let previous = try JSONTopLevelEditor.value(of: "statusLine", in: original)
        let previousCommand = line["command"] as? String
        line["type"] = "command"; line["command"] = command
        let edited = try JSONTopLevelEditor.set("statusLine", to: json(line), in: original)
        try verify(edited, matches: root)

        try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The file isn't ours at this point, so this copy is always the true original. It keeps the file's own permissions.
        try? FileManager.default.removeItem(at: backupURL)
        if existed { try FileManager.default.copyItem(at: settingsURL.resolvingSymlinksInPath(), to: backupURL) }
        let state = State(originalStatusLine: previous, originalCommand: previousCommand, installedCommand: command, installedHash: StableHash.hex(edited), fileExisted: existed)
        try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        try write(edited)
    }

    public func uninstall() throws {
        defer { try? FileManager.default.removeItem(at: stateURL) }
        guard let state = loadState(), let text = try? String(contentsOf: settingsURL, encoding: .utf8) else { return }
        guard let root = object(text) else { throw IntegrationError.unreadable }
        guard currentCommand(root) == state.installedCommand else { return }   // Someone else owns it now; leave it alone.
        // Untouched since we wrote it: put the original back byte for byte. Otherwise undo only our own key.
        let backup = StableHash.hex(text) == state.installedHash ? try? String(contentsOf: backupURL, encoding: .utf8) : nil
        let restored = try backup ?? JSONTopLevelEditor.set("statusLine", to: state.originalStatusLine, in: text)
        try verify(restored, matches: root)
        defer { try? FileManager.default.removeItem(at: backupURL) }
        if !state.fileExisted, object(restored)?.isEmpty == true { try FileManager.default.removeItem(at: settingsURL) } else { try write(restored) }
    }

    private var backupURL: URL { settingsURL.appendingPathExtension("agentroi-backup") }
    private func write(_ text: String) throws {
        // Resolve symlinks first: dotfile managers often link settings.json, and an atomic write would replace the link.
        let target = settingsURL.resolvingSymlinksInPath(), mode = try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
        try Data(text.utf8).write(to: target, options: .atomic)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
    }
    private func json(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
    private func verify(_ edited: String, matches root: [String: Any]) throws {
        guard var after = object(edited) else { throw IntegrationError.verificationFailed }
        var before = root
        before["statusLine"] = nil; after["statusLine"] = nil
        guard NSDictionary(dictionary: before) == NSDictionary(dictionary: after) else { throw IntegrationError.verificationFailed }
    }
}
