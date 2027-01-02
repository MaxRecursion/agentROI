import Foundation

public struct TokenCounts: Codable, Hashable, Sendable {
    public var input = 0, output = 0, cacheWrite5m = 0, cacheWrite1h = 0, cacheRead = 0
    public init(input: Int = 0, output: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0, cacheRead: Int = 0) {
        self.input = input; self.output = output; self.cacheWrite5m = cacheWrite5m; self.cacheWrite1h = cacheWrite1h; self.cacheRead = cacheRead
    }
    public var cacheWrite: Int { cacheWrite5m + cacheWrite1h }
    public var prompt: Int { input + cacheWrite + cacheRead }
    public var total: Int { prompt + output }
    /// Excludes cache reads, which dwarf everything else and say little about how much work was done.
    public var fresh: Int { input + cacheWrite + output }

    public static func + (a: TokenCounts, b: TokenCounts) -> TokenCounts {
        TokenCounts(input: a.input + b.input, output: a.output + b.output, cacheWrite5m: a.cacheWrite5m + b.cacheWrite5m,
                    cacheWrite1h: a.cacheWrite1h + b.cacheWrite1h, cacheRead: a.cacheRead + b.cacheRead)
    }
    public static func += (a: inout TokenCounts, b: TokenCounts) { a = a + b }
    /// Streaming writes the same request several times with growing counts; the largest is the final one.
    func merged(_ b: TokenCounts) -> TokenCounts {
        TokenCounts(input: max(input, b.input), output: max(output, b.output), cacheWrite5m: max(cacheWrite5m, b.cacheWrite5m),
                    cacheWrite1h: max(cacheWrite1h, b.cacheWrite1h), cacheRead: max(cacheRead, b.cacheRead))
    }
}

public enum UsageSource: String, Codable, Sendable, CaseIterable {
    case claudeTranscript, codexAppServer, copilotAPI, copilotCSV, cursorCSV, demo
    public var title: String {
        switch self {
        case .claudeTranscript: "Claude Code session metadata on this Mac"
        case .codexAppServer: "Codex app-server (local, documented)"
        case .copilotAPI: "GitHub billing API"
        case .copilotCSV: "GitHub AI usage report"
        case .cursorCSV: "Cursor usage export"
        case .demo: "Synthetic demo data"
        }
    }
}

/// One request, or one daily roll-up where the provider only reports days. Optional fields are unknown, never zero.
public struct UsageEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var provider: ProviderID
    public var source: UsageSource
    public var timestamp: Date
    public var model: String?
    public var sessionID: String?
    public var tokens: TokenCounts?
    public var credits: Decimal?
    public var billedUSD: Decimal?
    public var isDaily: Bool

    public init(id: String, provider: ProviderID, source: UsageSource, timestamp: Date, model: String? = nil, sessionID: String? = nil,
                tokens: TokenCounts? = nil, credits: Decimal? = nil, billedUSD: Decimal? = nil, isDaily: Bool = false) {
        self.id = id; self.provider = provider; self.source = source; self.timestamp = timestamp; self.model = model
        self.sessionID = sessionID; self.tokens = tokens; self.credits = credits; self.billedUSD = billedUSD; self.isDaily = isDaily
    }
}

/// De-duplicated collection of everything observed. Importing the same data twice is always a no-op.
public struct UsageLedger: Sendable {
    public struct MergeResult: Hashable, Sendable {
        public var inserted = 0, updated = 0, duplicates = 0
        public var changedIDs: Set<String> = []
        public init() {}
    }
    public private(set) var events: [String: UsageEvent] = [:]
    public init(_ events: [UsageEvent] = []) { _ = merge(events) }

    public var sorted: [UsageEvent] { events.values.sorted { $0.timestamp < $1.timestamp } }

    @discardableResult
    public mutating func merge(_ incoming: [UsageEvent]) -> MergeResult {
        var result = MergeResult()
        for event in incoming {
            guard var existing = events[event.id] else {
                events[event.id] = event; result.inserted += 1; result.changedIDs.insert(event.id); continue
            }
            let before = existing
            if event.source == .claudeTranscript, let a = existing.tokens, let b = event.tokens {
                existing.tokens = a.merged(b)
                existing.timestamp = min(existing.timestamp, event.timestamp)
            } else {
                existing = event   // Reports restate whole rows, so the newest statement wins.
            }
            if existing == before { result.duplicates += 1 } else {
                events[event.id] = existing; result.updated += 1; result.changedIDs.insert(event.id)
            }
        }
        return result
    }
    public mutating func remove(provider: ProviderID) { events = events.filter { $0.value.provider != provider } }
}
