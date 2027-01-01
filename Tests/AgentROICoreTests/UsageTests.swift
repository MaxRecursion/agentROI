import Foundation
import Testing
@testable import AgentROICore

private func line(_ id: String, output: Int = 100, input: Int = 10, read: Int = 1_000, time: String = "2026-12-19T05:00:00Z", model: String = "claude-opus-5-6", session: String = "s1", content: String = "SECRET PROMPT") -> String {
    #"{"type":"assistant","timestamp":"\#(time)","sessionId":"\#(session)","requestId":"r-\#(id)","uuid":"\#(UUID().uuidString)","message":{"id":"\#(id)","model":"\#(model)","content":[{"type":"text","text":"\#(content)"}],"usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":300,"cache_read_input_tokens":\#(read),"cache_creation":{"ephemeral_5m_input_tokens":100,"ephemeral_1h_input_tokens":200}}}}"# + "\n"
}

@Suite("Claude Code usage") struct ClaudeUsageTests {
    private func total(_ folder: TemporaryFolder) -> (UsageLedger, UsageLedger.MergeResult) {
        var ledger = UsageLedger(); let merged = ledger.merge(TranscriptScanner(root: folder.url).scan().events); return (ledger, merged)
    }

    @Test func repeatedLinesForOneRequestCountOnce() {
        let folder = TemporaryFolder()
        // Claude Code writes one line per content block, each repeating the same usage while the output grows.
        folder.write(line("a", output: 1) + line("a", output: 60) + line("a", output: 100) + line("b"), to: "p/s1.jsonl")
        let (ledger, _) = total(folder)
        #expect(ledger.events.count == 2)
        #expect(ledger.sorted.compactMap(\.tokens?.output).reduce(0, +) == 200)
        #expect(ledger.sorted.first?.tokens?.cacheWrite5m == 100); #expect(ledger.sorted.first?.tokens?.cacheWrite1h == 200)
    }

    @Test func resumedAndSetAsideCopiesCountOnce() {
        let folder = TemporaryFolder()
        folder.write(line("a") + line("b"), to: "p/s1.jsonl")
        folder.write(line("a") + line("b") + line("c"), to: "p/s2.jsonl")
        folder.write(line("a"), to: "p/s1.jsonl.superseded-123")
        #expect(total(folder).0.events.count == 3)
    }

    @Test func onlyNewBytesAreRead() {
        let folder = TemporaryFolder(), scanner = TranscriptScanner(root: folder.url)
        folder.write(line("a"), to: "p/s1.jsonl")
        let first = scanner.scan()
        #expect(scanner.scan(cursors: first.cursors).events.isEmpty)
        folder.append(line("b"), to: "p/s1.jsonl")
        #expect(scanner.scan(cursors: first.cursors).events.map(\.id) == ["claude|b|r-b"])
    }

    @Test func interruptedLineWaitsForItsEnd() {
        let folder = TemporaryFolder(), scanner = TranscriptScanner(root: folder.url), whole = line("b"), half = whole.index(whole.startIndex, offsetBy: 80)
        folder.write(line("a") + whole[..<half], to: "p/s1.jsonl")
        let first = scanner.scan()
        #expect(first.events.count == 1); #expect(first.malformed == 0)
        folder.append(String(whole[half...]), to: "p/s1.jsonl")
        #expect(scanner.scan(cursors: first.cursors).events.map(\.id) == ["claude|b|r-b"])
    }

    @Test func replacedFileIsReadAgainWithoutDoubleCounting() {
        let folder = TemporaryFolder(), scanner = TranscriptScanner(root: folder.url)
        folder.write(line("a") + line("b"), to: "p/s1.jsonl")
        let first = scanner.scan()
        var ledger = UsageLedger(first.events)
        folder.write(line("c") + line("a") + line("d"), to: "p/s1.jsonl")
        let second = scanner.scan(cursors: first.cursors)
        #expect(second.rotated == 1)
        _ = ledger.merge(second.events)
        #expect(Set(ledger.events.keys) == ["claude|a|r-a", "claude|b|r-b", "claude|c|r-c", "claude|d|r-d"])
    }

    @Test func deletedLogsKeepTheirHistory() {
        let folder = TemporaryFolder(), scanner = TranscriptScanner(root: folder.url)
        folder.write(line("a"), to: "p/s1.jsonl")
        let first = scanner.scan(); var ledger = UsageLedger(first.events)
        try? FileManager.default.removeItem(at: folder.url.appendingPathComponent("p"))
        _ = ledger.merge(scanner.scan(cursors: first.cursors).events)
        #expect(ledger.events.count == 1)
    }

    @Test func contentIsNeverKept() throws {
        let folder = TemporaryFolder()
        folder.write(line("a", content: "SECRET PROMPT") + #"{"type":"user","message":{"role":"user","content":"SECRET PROMPT"}}"# + "\n", to: "p/s1.jsonl")
        let stored = String(decoding: try JSONEncoder().encode(TranscriptScanner(root: folder.url).scan().events), as: UTF8.self)
        #expect(!stored.contains("SECRET")); #expect(stored.contains("claude-opus-5.6"))
    }

    @Test func syntheticAndBrokenLinesAreNotUsage() {
        let folder = TemporaryFolder()
        folder.write(line("x", model: "<synthetic>") + #"{"type":"assistant","message":{"usage":{"# + "\n" + line("a"), to: "p/s1.jsonl")
        let scan = TranscriptScanner(root: folder.url).scan()
        #expect(scan.events.count == 1); #expect(scan.malformed == 1)
    }

    @Test func missingFolderIsEmptyNotAnError() {
        #expect(TranscriptScanner(root: URL(fileURLWithPath: "/nonexistent")).scan().events.isEmpty)
    }

    @Test func contextSnapshotsAreNotUsage() {
        // The status line also carries context_window totals. Only account limits may be read from it.
        let json = #"{"context_window":{"total_input_tokens":150000,"used_percentage":75},"cost":{"total_cost_usd":3.2}}"#
        #expect(RateLimitCapture.readings(from: Data(json.utf8), now: Fixture.now).isEmpty)
    }
}

@Suite("Imports") struct ImportTests {
    let cursor = """
    Date,Kind,Model,Max Mode,Input (w/ Cache Write),Input (w/o Cache Write),Cache Read,Output Tokens,Total Tokens,Cost
    "2026-12-18T10:00:00.000Z","Included","claude-sonnet-5.6","No","100","200","3000","50","3350","Included"
    "2026-12-18T11:00:00.000Z","On-Demand","gpt-6.2-sol","No","0","500","0","70","570","$0.42"
    """

    @Test func sameFileTwiceAddsNothing() throws {
        var ledger = UsageLedger()
        #expect(ledger.merge(try UsageCSVImporter.parse(cursor).events).inserted == 2)
        let again = ledger.merge(try UsageCSVImporter.parse(cursor).events)
        #expect(again.inserted == 0); #expect(again.duplicates == 2); #expect(ledger.events.count == 2)
    }

    @Test func overlappingExportsAddOnlyNewRows() throws {
        var ledger = UsageLedger(try UsageCSVImporter.parse(cursor).events)
        let later = cursor + "\n\"2026-12-19T09:00:00.000Z\",\"Included\",\"claude-sonnet-5.6\",\"No\",\"0\",\"10\",\"0\",\"5\",\"15\",\"Included\""
        #expect(ledger.merge(try UsageCSVImporter.parse(later).events).inserted == 1)
    }

    @Test func includedAndExtraUsageStaySeparate() throws {
        let events = try UsageCSVImporter.parse(cursor).events
        #expect(events.map(\.billedUSD) == [0, d("0.42")])
        #expect(events[0].tokens == TokenCounts(input: 200, output: 50, cacheWrite5m: 100, cacheRead: 3_000))
    }

    @Test func missingTokenColumnsStayUnknown() throws {
        let result = try UsageCSVImporter.parse("Date,Model,Cost\n2026-12-18,auto,$1.00")
        #expect(result.events.first?.tokens == nil); #expect(!result.notes.isEmpty)
    }

    @Test func unrelatedFilesAreRefused() {
        #expect(throws: CSVImportError.self) { try UsageCSVImporter.parse("Name,Email\nA,b@example.com") }
    }

    @Test func copilotReportAndAPIShareKeys() throws {
        let csv = "date,product,sku,quantity,unit_type,applied_cost_per_quantity,gross_amount,discount_amount,net_amount,username,model,input,output,cache_read,cache_write\n2026-12-18,Copilot,Copilot AI Credits,42.5,ai-credits,0.01,0.425,0.425,0,me,Claude Sonnet 5.6,1000,200,5000,0\n2026-12-18,Actions,Compute,10,minutes,0.008,0.08,0,0.08,me,,,,,"
        let imported = try UsageCSVImporter.parse(csv)
        #expect(imported.events.count == 1); #expect(imported.events.first?.credits == d("42.5"))
        let api = #"{"timePeriod":{"year":2026,"month":12,"day":18},"user":"me","usageItems":[{"product":"Copilot","sku":"Copilot AI Credits","model":"Claude Sonnet 5.6","unitType":"ai-credits","pricePerUnit":0.01,"grossQuantity":42.5,"grossAmount":0.425,"discountQuantity":42.5,"discountAmount":0.425,"netQuantity":0,"netAmount":0}]}"#
        let synced = try JSONDecoder().decode(CopilotUsageReport.self, from: Data(api.utf8)).events(day: date("2026-12-18"))
        #expect(synced.map(\.id) == imported.events.map(\.id))
    }

    @Test func exportDefusesFormulasAndKeepsUnknownBlank() {
        let event = UsageEvent(id: "1", provider: .cursor, source: .cursorCSV, timestamp: Fixture.now, model: "=HYPERLINK(\"x\")")
        let row = UsageCSV.string([event]).split(separator: "\n")[1]
        #expect(row.contains("\"'=HYPERLINK(\"\"x\"\")\"")); #expect(row.hasSuffix(",,,,,,,"))
    }
}

@Suite("Limits") struct LimitTests {
    private func reading(_ used: Double, reset: String, seen: String, _ window: QuotaWindow = .fiveHour) -> QuotaReading {
        QuotaReading(provider: .anthropic, window: window, usedPercent: used, resetsAt: date(reset), observedAt: date(seen))
    }

    @Test func documentedFieldsAreRead() {
        let json = #"{"rate_limits":{"five_hour":{"used_percentage":42.5,"resets_at":1797760800},"seven_day":{"used_percentage":18,"resets_at":1798000000}}}"#
        let readings = RateLimitCapture.readings(from: Data(json.utf8), now: Fixture.now)
        #expect(readings.map(\.window).sorted() == [.fiveHour, .weekly])
        #expect(readings.first { $0.window == .fiveHour }?.usedPercent == 42.5)
        #expect(readings.first { $0.window == .fiveHour }?.resetsAt == Date(timeIntervalSince1970: 1_797_760_800))
    }

    @Test func absentFieldsAreUnknownNotZero() {
        #expect(RateLimitCapture.readings(from: Data(#"{"model":{"id":"claude-opus-5-6"}}"#.utf8), now: Fixture.now).isEmpty)
        #expect(QuotaStatus.resolve([], provider: .anthropic, window: .weekly, now: Fixture.now) == .unknown)
        #expect(QuotaStatus.resolve([], provider: .anthropic, window: .weekly, now: Fixture.now).percent == nil)
    }

    @Test func aWindowPastItsResetNoLongerShowsTheOldPercentage() {
        let old = reading(88, reset: "2026-12-20T05:00:00Z", seen: "2026-12-20T04:30:00Z")
        #expect(QuotaStatus.resolve([old], provider: .anthropic, window: .fiveHour, now: date("2026-12-20T04:45:00Z")).percent == 88)
        #expect(QuotaStatus.resolve([old], provider: .anthropic, window: .fiveHour, now: date("2026-12-20T05:00:01Z")) == .rolledOver(at: date("2026-12-20T05:00:00Z")))
    }

    @Test func peaksComeFromEveryWindowInTheLastMonth() {
        let readings = [reading(30, reset: "2026-12-10T00:00:00Z", seen: "2026-12-09T00:00:00Z", .weekly), reading(71, reset: "2026-12-10T00:00:00Z", seen: "2026-12-09T20:00:00Z", .weekly),
                        reading(12, reset: "2026-12-24T00:00:00Z", seen: "2026-12-19T00:00:00Z", .weekly), reading(99, reset: "2026-10-01T00:00:00Z", seen: "2026-09-30T00:00:00Z", .weekly)]
        #expect(QuotaHistory.peaks(readings, provider: .anthropic, since: date("2026-11-21"))[.weekly] == 71)
        #expect(QuotaHistory.windowsObserved(readings, provider: .anthropic, window: .weekly, since: date("2026-11-21")) == 2)
    }

    @Test func aCommandThatAnswersQuitsOrHangsEndsOnlyTheSync() async throws {
        let folder = TemporaryFolder()
        func script(_ name: String, _ body: String) throws -> URL {
            folder.write("#!/bin/sh\n" + body + "\n", to: name)
            let url = folder.url.appendingPathComponent(name)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            return url
        }
        let limits = #"{"id":1,"result":{"rateLimits":{"planType":"plus","primary":{"usedPercent":12,"windowDurationMins":10080,"resetsAt":1798000000}}}}"#, usage = #"{"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-18","tokens":900}]}}"#
        let answer = try await CodexAppServer.fetch(binary: try script("answers", "echo '\(usage)'; echo '\(limits)'; cat > /dev/null"), timeout: 5, now: Fixture.now)
        #expect(answer.planType == "plus"); #expect(answer.readings.map(\.usedPercent) == [12]); #expect(answer.events.count == 1)
        let quits = try script("quits", "exit 0"), hangs = try script("hangs", "sleep 3")
        await #expect(throws: CodexAppServer.Failure.noReply) { try await CodexAppServer.fetch(binary: quits, timeout: 5) }
        let started = Date()
        await #expect(throws: CodexAppServer.Failure.noReply) { try await CodexAppServer.fetch(binary: hangs, timeout: 0.3) }
        #expect(Date().timeIntervalSince(started) < 2)
        await #expect(throws: CodexAppServer.Failure.notInstalled) { try await CodexAppServer.fetch(binary: folder.url.appendingPathComponent("missing"), timeout: 1) }
    }

    @Test func codexRepliesMayArriveOutOfOrder() {
        var replies = CodexAppServer.Replies()
        replies.consume(Data(#"{"method":"something/changed","params":{}}"#.utf8), now: Fixture.now)
        replies.consume(Data(#"{"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-18","tokens":1200}]}}"#.utf8), now: Fixture.now)
        #expect(!replies.isComplete)
        replies.consume(Data(#"{"id":1,"result":{"rateLimits":{"planType":"plus","primary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1797760800},"secondary":{"usedPercent":40,"windowDurationMins":10080,"resetsAt":1798000000}}}}"#.utf8), now: Fixture.now)
        #expect(replies.isComplete); #expect(replies.planType == "plus")
        #expect(replies.readings.map(\.usedPercent) == [12, 40]); #expect(replies.events.first?.isDaily == true)
    }
}

@Suite("Status line integration") struct StatusLineTests {
    private func integration(_ folder: TemporaryFolder) -> StatusLineIntegration {
        StatusLineIntegration(settingsURL: folder.url.appendingPathComponent("settings.json"), stateURL: folder.url.appendingPathComponent("state.json"), helperPath: "/Applications/Agent ROI.app/Contents/Helpers/agentroi-statusline")
    }

    @Test(arguments: [
        "{\n  \"model\": \"opus\",\n  \"statusLine\": {\n    \"type\": \"command\",\n    \"command\": \"~/.claude/line.sh\",\n    \"padding\": 0\n  },\n  \"hooks\": {}\n}\n",
        "{\"permissions\":{\"allow\":[\"Bash(ls:*)\"]}}", "{}", "{\n\t\"env\": {\"A\": \"}\\\"{\"}\n}"])
    func turningOffRestoresTheFileExactly(original: String) throws {
        let folder = TemporaryFolder(), link = integration(folder)
        folder.write(original, to: "settings.json")
        try link.install()
        #expect(link.status() == .on)
        #expect(folder.read("settings.json")?.contains("agentroi-statusline") == true)
        try link.uninstall()
        #expect(folder.read("settings.json") == original)
        #expect(link.status() == .off)
    }

    @Test func otherSettingsChangedMeanwhileSurvive() throws {
        let folder = TemporaryFolder(), link = integration(folder)
        folder.write("{\n  \"model\": \"opus\"\n}", to: "settings.json")
        try link.install()
        folder.write(folder.read("settings.json")!.replacingOccurrences(of: "\"opus\"", with: "\"sonnet\""), to: "settings.json")
        try link.uninstall()
        #expect(folder.read("settings.json")?.contains("\"sonnet\"") == true); #expect(folder.read("settings.json")?.contains("statusLine") == false)
    }

    @Test func brokenSettingsAreLeftAlone() {
        let folder = TemporaryFolder(), link = integration(folder)
        folder.write("{ not json", to: "settings.json")
        #expect(throws: (any Error).self) { try link.install() }
        #expect(folder.read("settings.json") == "{ not json")
    }

    @Test func anotherToolsStatusLineIsNotRemoved() throws {
        let folder = TemporaryFolder(), link = integration(folder)
        folder.write("{}", to: "settings.json")
        try link.install()
        folder.write(#"{"statusLine":{"type":"command","command":"other"}}"#, to: "settings.json")
        #expect(link.status() == .replacedByAnotherTool)
        try? link.uninstall()
        #expect(folder.read("settings.json") == #"{"statusLine":{"type":"command","command":"other"}}"#)
    }
}
