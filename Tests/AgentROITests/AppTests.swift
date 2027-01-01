#if os(macOS)
import AgentROICore
import Foundation
import Testing
@testable import AgentROI

/// Drives the real app model, database, Keychain and status line helper through whole sessions, with relaunches in between.
/// Needs the temporary home that `scripts/test.sh` sets up. Without it these tests are skipped, so they can't touch a real account.
@MainActor @Suite(.serialized, .enabled(if: Isolation.folder != nil && ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] != nil, "Run scripts/test.sh"))
struct AppTests {
    private final class Anchor {}
    private struct Offline: HTTPTransport {
        func send(_ request: HTTPRequest) async throws -> HTTPResponse { throw URLError(.notConnectedToInternet) }
    }

    @Test func keychainSavesUpdatesAndForgets() throws {
        defer { Keychain.delete("test") }
        try Keychain.save("one", as: "test"); #expect(Keychain.read("test") == "one")
        try Keychain.save("two", as: "test"); #expect(Keychain.read("test") == "two")
        Keychain.delete("test"); #expect(Keychain.read("test") == nil)
    }

    @Test(.timeLimit(.minutes(5))) func aWholeLifeWithTheApp() async throws {
        AppModel.bundledHelper = Bundle(for: Anchor.self).bundleURL.deletingLastPathComponent().appending(path: "agentroi-statusline")
        let files = FileManager.default, claude = TranscriptScanner.defaultRoot().deletingLastPathComponent(), home = Store.folder.deletingLastPathComponent()
        try files.createDirectory(at: claude.appending(path: "projects/p"), withIntermediateDirectories: true)
        let now = Date(), day = 86_400.0, settings = claude.appending(path: "settings.json"), original = "{\n  \"model\": \"opus\",\n  \"statusLine\": { \"type\": \"command\", \"command\": \"echo mine\", \"padding\": 1 },\n  \"env\": {\"A\": \"1\"}\n}\n"
        try original.write(to: settings, atomically: true, encoding: .utf8)
        let log = claude.appending(path: "projects/p/s1.jsonl")
        try ((0..<20).map { line("m\($0)", now.addingTimeInterval(-Double($0) * day)) }.joined() + line("m0", now)).write(to: log, atomically: true, encoding: .utf8)

        // First launch and onboarding
        var m = await launch()
        check("first launch asks to set up", m.needsOnboarding && m.subscriptions.isEmpty)
        m.edit { $0.marketEnabled = false }
        m.setSubscriptions(try PoolAllocator.allocate(pool: 4_300, to: [Subscription(provider: .anthropic, name: "Claude Pro", price: .inr(2_399), fromPool: true)]) + [Subscription(provider: .cursor, name: "Cursor", price: .inr(654))])
        m.finishOnboarding(); await quiet(m); await wait("total") { m.dashboard?.spend.monthly == 4_954 }
        check("₹4,300 split plus ₹654 is ₹4,954", m.dashboard?.spend.monthly == 4_954, "\(String(describing: m.dashboard?.spend.monthly))")
        check("onboarding is done", !m.needsOnboarding)
        m = await launch()
        check("relaunch keeps subscriptions and settings", m.subscriptions.count == 3 && !m.needsOnboarding && m.dashboard?.spend.annual == 59_448, "\(m.subscriptions.map(\.name)) \(String(describing: m.dashboard?.spend.annual))")

        // Nothing connected
        m.syncEverything(); await wait("notice") { m.notice != nil }
        check("sync with nothing connected says so", m.notice?.text.hasPrefix("Nothing is connected") == true, m.notice?.text ?? "nil"); m.notice = nil

        // Claude usage
        m.setClaudeUsage(true); await wait("scan") { m.eventCount == 20 }; await quiet(m)
        check("20 requests counted once, the repeat folded", m.eventCount == 20, "\(m.eventCount)")
        check("usage reaches the dashboard", m.dashboard?.byProvider[.anthropic] != nil)
        m = await launch(); await quiet(m)
        check("relaunch keeps usage without counting twice", m.eventCount == 20, "\(m.eventCount)")
        let more = try FileHandle(forWritingTo: log); more.seekToEndOfFile(); more.write(Data(line("new", now).utf8)); try more.close()
        await m.sync(.claudeUsage); await quiet(m)
        check("only the appended request is added", m.eventCount == 21, "\(m.eventCount)")

        // Claude limits
        m.setClaudeLimits(true); await quiet(m)
        check("status line installed", m.connections[.claudeLimits]?.state == .ok, m.connections[.claudeLimits]?.message ?? "nil")
        let edited = (try? String(contentsOf: settings, encoding: .utf8)) ?? ""
        check("other Claude settings untouched", edited.contains("\"env\": {\"A\": \"1\"}") && edited.contains("\"model\": \"opus\"") && edited != original)
        let reset = Int(now.timeIntervalSince1970) + 7_200
        let shown = (try? helper(#"{"rate_limits":{"five_hour":{"used_percentage":83,"resets_at":\#(reset)},"seven_day":{"used_percentage":41,"resets_at":\#(reset + 200_000)}}}"#)) ?? ""
        check("the original status line still prints", shown == "mine\n", shown)
        await m.sync(.claudeLimits); await quiet(m)
        check("limits are read", m.quota(.anthropic, .fiveHour).percent == 83 && m.tightestClaudeLimit == 83, "\(m.quota(.anthropic, .fiveHour))")
        await m.tick(); await quiet(m)
        check("an alert is kept in the app", m.alerts.contains { $0.kind == .limit } && m.unseenAlerts > 0, "\(m.alerts.map(\.title))")
        let count = m.alerts.count; await m.tick(); await quiet(m)
        check("the same alert isn't repeated", m.alerts.count == count, "\(m.alerts.map(\.id))")
        m.markAlertsSeen(); await quiet(m); m = await launch()
        check("relaunch keeps limits, alerts and what was seen", m.quota(.anthropic, .weekly).percent == 41 && m.alerts.count == count && m.unseenAlerts == 0, "\(m.alerts.count) \(m.unseenAlerts)")

        // Cursor CSV, by hand and from a watched folder
        let exports = home.appending(path: "exports"); try files.createDirectory(at: exports, withIntermediateDirectories: true)
        let iso = ISO8601DateFormatter().string(from: now.addingTimeInterval(-day)), iso2 = ISO8601DateFormatter().string(from: now.addingTimeInterval(-2 * day))
        let head = "Date,Kind,Model,Max Mode,Input (w/ Cache Write),Input (w/o Cache Write),Cache Read,Output Tokens,Total Tokens,Cost\n", a = "\"\(iso)\",\"Included\",\"claude-sonnet-5.6\",\"No\",\"100\",\"200\",\"3000\",\"50\",\"3350\",\"Included\"\n", b = "\"\(iso2)\",\"On-Demand\",\"gpt-6.2-sol\",\"No\",\"0\",\"500\",\"0\",\"70\",\"570\",\"$0.42\"\n"
        try (head + a).write(to: exports.appending(path: "one.csv"), atomically: true, encoding: .utf8); try "x,y\n1,2\n".write(to: exports.appending(path: "other.csv"), atomically: true, encoding: .utf8)
        m.importCSV(at: exports.appending(path: "one.csv")); check("CSV import adds a record", m.notice?.text == "Added 1 Cursor record", m.notice?.text ?? "nil")
        m.importCSV(at: exports.appending(path: "one.csv")); check("same CSV again adds nothing", m.notice?.text.hasPrefix("Nothing new") == true, m.notice?.text ?? "nil")
        m.importCSV(at: exports.appending(path: "other.csv")); check("an unknown CSV is refused", m.notice?.tone == .problem, m.notice?.text ?? "nil")
        try (head + a + b).write(to: exports.appending(path: "two.csv"), atomically: true, encoding: .utf8)
        m.setWatchedFolder(exports); await wait("folder") { m.eventCount == 23 }; await quiet(m)
        check("the watched folder adds only the new row", m.eventCount == 23, "\(m.eventCount)")
        check("billed extra usage is found", m.billedUsage(.cursor) == Decimal(string: "0.42"), "\(String(describing: m.billedUsage(.cursor)))")
        try files.removeItem(at: exports); m.notice = nil; m.syncEverything(); await wait("notice") { m.notice != nil }
        check("a failing source is named, not hidden", m.notice?.tone == .problem, m.notice?.text ?? "nil")

        // Demo and real data never mix
        let real = m.subscriptions, seen = m.eventCount
        try (0..<4_000).map { line("bulk\($0)", now.addingTimeInterval(-Double($0) * 60), session: "s\($0 % 9)") }.joined().write(to: claude.appending(path: "projects/p/s2.jsonl"), atomically: true, encoding: .utf8)
        let syncing = m; async let scanning: Void = syncing.sync(.claudeUsage)
        await Task.yield(); m.enterDemo(); await scanning; await quiet(m)
        check("a sync in flight stays out of the sample account", m.isDemo && m.eventCount == DemoData.make(now: Date()).events.count, "\(m.eventCount)")
        check("the sample has alerts of its own", !m.alerts.isEmpty, "")
        m.edit { $0.budget = 1 }; m.setSubscriptions([]); await quiet(m)
        m.exitDemo(); check("leaving the sample never flashes onboarding", !m.needsOnboarding); await wait("reload") { m.isLoaded && m.dashboard != nil }; await quiet(m)
        check("the real account comes back unchanged", m.subscriptions == real && m.preferences.budget != 1 && m.eventCount >= seen, "\(m.subscriptions.count) \(m.eventCount)")
        await m.sync(.claudeUsage); await quiet(m); check("the interrupted sync is done again", m.eventCount == seen + 4_000, "\(m.eventCount)")

        // Taking data out again
        m.setClaudeLimits(false); check("turning limits off restores settings byte for byte", (try? String(contentsOf: settings, encoding: .utf8)) == original)
        m.setClaudeLimits(true); await quiet(m)
        m.deleteUsage(.anthropic); await quiet(m); await m.tick(); await quiet(m)
        check("deleted Claude usage stays deleted", m.eventCount == 2 && !m.preferences.claudeEnabled && (try? String(contentsOf: settings, encoding: .utf8)) == original, "\(m.eventCount)")
        m = await launch(); check("also after a relaunch", m.eventCount == 2, "\(m.eventCount)")
        m.setClaudeLimits(true); await quiet(m); await m.deleteEverything(); await quiet(m)
        check("erasing everything starts over", m.needsOnboarding && m.subscriptions.isEmpty && m.eventCount == 0)
        check("nothing is left behind", (try? String(contentsOf: settings, encoding: .utf8)) == original && !files.fileExists(atPath: Store.folder.appending(path: "bin").path) && !files.fileExists(atPath: Store.folder.appending(path: "claude-limits.jsonl").path) && !files.fileExists(atPath: Store.folder.appending(path: "statusline.json").path), "\((try? files.contentsOfDirectory(atPath: Store.folder.path)) ?? [])")
        m = await launch(); check("a relaunch finds nothing", m.needsOnboarding && m.eventCount == 0 && m.alerts.isEmpty)
        check("transcripts are untouched", files.fileExists(atPath: log.path))

        // Started with --demo, then switched to real data
        let d = AppModel(transport: Offline()); await d.start(demo: true); d.exitDemo(); await wait("reload") { d.isLoaded }; check("sample launch can move on to real data", d.needsOnboarding)
    }

    // MARK: Tools

    private func check(_ name: String, _ isTrue: Bool, _ detail: @autoclosure () -> String = "", at place: SourceLocation = #_sourceLocation) {
        #expect(isTrue, "\(name). \(detail())", sourceLocation: place)
    }
    private func wait(_ what: String, _ seconds: Double = 15, until: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !until(), Date() < end { try? await Task.sleep(for: .milliseconds(15)) }
        if !until() { Issue.record("Waited too long for \(what)") }
    }
    private func launch() async -> AppModel {
        let model = AppModel(transport: Offline())
        await model.start(); await wait("dashboard") { model.dashboard != nil }
        return model
    }
    private func quiet(_ model: AppModel) async {
        await wait("idle") { model.busy.isEmpty }
        await model.flush(); try? await Task.sleep(for: .milliseconds(120)); await model.flush()
    }
    private func line(_ id: String, _ when: Date, output: Int = 400, session: String = "s1") -> String {
        #"{"type":"assistant","timestamp":"\#(ISO8601DateFormatter().string(from: when))","sessionId":"\#(session)","requestId":"r-\#(id)","uuid":"\#(UUID().uuidString)","message":{"id":"\#(id)","model":"claude-opus-5-6","content":[{"type":"text","text":"SECRET PROMPT"}],"usage":{"input_tokens":10,"output_tokens":\#(output),"cache_creation_input_tokens":300,"cache_read_input_tokens":1000}}}"# + "\n"
    }
    private func helper(_ json: String) throws -> String {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = Store.folder.appending(path: "bin/agentroi-statusline"); process.standardInput = input; process.standardOutput = output
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(json.utf8)); try input.fileHandleForWriting.close(); process.waitUntilExit()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}
#endif
