import Foundation

/// Tokens for one model at one prompt-size tier. Keeping the tier means long-context prices apply only where they should.
public struct UsageCell: Hashable, Sendable {
    public var model: String
    public var promptCeiling: Int
    static func ceiling(_ prompt: Int) -> Int { prompt <= 100_000 ? 100_000 : prompt <= 200_000 ? 200_000 : prompt <= 272_000 ? 272_000 : .max }
}

public struct DayLoad: Sendable {
    public var tokens = TokenCounts()
    public var cells: [UsageCell: TokenCounts] = [:]
    public var requests = 0
    public var sessions: Set<String> = []
    public var credits: Decimal?
    public var billedUSD: Decimal?
}

public struct ProviderWorkload: Identifiable, Sendable {
    public var provider: ProviderID
    public var id: ProviderID { provider }
    /// Keyed by local day index. A missing day inside the observed range means no activity; before it, unknown.
    public var days: [Int: DayLoad] = [:]
    public var observedDays = 0
    public var sources: Set<UsageSource> = []
    public var quotaPeaks: [QuotaWindow: Double] = [:]
    public var quotaWeeksObserved = 0

    public var activeDays: Int { days.values.filter { $0.tokens.total > 0 || ($0.credits ?? 0) > 0 || $0.requests > 0 }.count }
    public var tokens: TokenCounts { days.values.reduce(.init()) { $0 + $1.tokens } }
    public var sessions: Int { days.values.reduce(into: Set<String>()) { $0.formUnion($1.sessions) }.count }
    public var credits: Decimal? { let known = days.values.compactMap(\.credits); return known.isEmpty ? nil : known.reduce(0, +) }
    public var tokensByModel: [String: TokenCounts] { days.values.reduce(into: [:]) { out, day in for (cell, t) in day.cells { out[cell.model, default: .init()] += t } } }
    /// Model-level tokens exist, so a published price list can be applied.
    public var isPriceable: Bool { days.values.contains { !$0.cells.isEmpty } && days.values.allSatisfy { $0.tokens.total == 0 || !$0.cells.isEmpty } }
}

/// What period a source vouches for. Silence inside it means no activity; silence outside it means nobody looked.
public struct Coverage: Codable, Hashable, Sendable {
    public var from: Date?, through: Date?
    public init(from: Date? = nil, through: Date? = nil) { self.from = from; self.through = through }
}

/// The last 30 days of real activity, per provider. Nothing is filled in for days nobody observed.
public struct WorkloadProfile: Sendable {
    public static let windowDays = 30
    public var today: Int
    public var providers: [ProviderID: ProviderWorkload]
    public var bursts: [ActivityWindow]
    public var peakConcurrentSessions: Int

    public func workload(_ id: ProviderID) -> ProviderWorkload? { providers[id] }
    public var observedDays: Int { providers.values.map(\.observedDays).max() ?? 0 }
    public var activeDays: Int { providers.values.reduce(into: Set<Int>()) { set, p in set.formUnion(p.days.filter { $0.value.tokens.total > 0 || $0.value.requests > 0 || ($0.value.credits ?? 0) > 0 }.keys) }.count }

    public static func build(events: [UsageEvent], readings: [QuotaReading] = [], coverage: [ProviderID: Coverage] = [:], now: Date, clock: LocalClock = .india) -> WorkloadProfile {
        let today = clock.dayIndex(now), first = today - windowDays + 1, windowStart = clock.startOfDay(first)
        var providers: [ProviderID: ProviderWorkload] = [:], recent: [UsageEvent] = [], earliest: [ProviderID: Int] = [:]
        for event in events where event.timestamp <= now {
            let day = clock.dayIndex(event.timestamp)
            earliest[event.provider] = min(earliest[event.provider] ?? day, day)
            guard day >= first else { continue }
            recent.append(event)
            var load = providers[event.provider] ?? ProviderWorkload(provider: event.provider)
            var entry = load.days[day] ?? DayLoad()
            if let tokens = event.tokens {
                entry.tokens += tokens
                if let model = event.model { entry.cells[UsageCell(model: model, promptCeiling: event.isDaily ? 100_000 : UsageCell.ceiling(tokens.prompt)), default: .init()] += tokens }
            }
            entry.requests += event.isDaily ? 0 : 1
            if let session = event.sessionID { entry.sessions.insert(session) }
            if let credits = event.credits { entry.credits = (entry.credits ?? 0) + credits }
            if let billed = event.billedUSD { entry.billedUSD = (entry.billedUSD ?? 0) + billed }
            load.days[day] = entry; load.sources.insert(event.source)
            providers[event.provider] = load
        }
        for id in Set(readings.map(\.provider)).union(coverage.keys) where providers[id] == nil { providers[id] = ProviderWorkload(provider: id) }
        for id in Array(providers.keys) {
            let start = [earliest[id], coverage[id]?.from.map(clock.dayIndex)].compactMap { $0 }.min(), end = min(today, coverage[id]?.through.map(clock.dayIndex) ?? today)
            providers[id]!.observedDays = start.map { max(0, end - max($0, first) + 1) } ?? 0
            providers[id]!.quotaPeaks = QuotaHistory.peaks(readings, provider: id, since: windowStart)
            providers[id]!.quotaWeeksObserved = QuotaHistory.windowsObserved(readings, provider: id, window: .weekly, since: windowStart)
        }
        let claude = recent.filter { $0.provider == .anthropic }
        return WorkloadProfile(today: today, providers: providers, bursts: ActivityWindow.compute(claude), peakConcurrentSessions: concurrency(recent))
    }

    /// Most sessions active inside one ten-minute slot.
    static func concurrency(_ events: [UsageEvent]) -> Int {
        var slots: [Int: Set<String>] = [:]
        for event in events { if let id = event.sessionID { slots[Int(event.timestamp.timeIntervalSince1970 / 600), default: []].insert(id) } }
        return slots.values.map(\.count).max() ?? 0
    }
}

/// A provider's workload expressed at someone's published token prices.
public struct PricedWorkload: Sendable {
    public var perDay: [Int: Decimal]
    public var total: Decimal
    /// Share of tokens whose model isn't in the price list. Those are unknown, not free.
    public var unpricedShare: Double
    public var unpricedModels: [String]

    public init?(_ workload: ProviderWorkload, table: PriceTable) {
        guard workload.isPriceable else { return nil }
        var perDay: [Int: Decimal] = [:], total: Decimal = 0, unpriced = 0, all = 0, missing: Set<String> = []
        for (day, load) in workload.days {
            var sum: Decimal = 0
            for (cell, tokens) in load.cells {
                all += tokens.total
                guard let rate = table.rate(cell.model, prompt: cell.promptCeiling) else { unpriced += tokens.total; missing.insert(cell.model); continue }
                sum += rate.cost(tokens)
            }
            perDay[day] = sum; total += sum
        }
        self.perDay = perDay; self.total = total; unpricedShare = all == 0 ? 0 : Double(unpriced) / Double(all); unpricedModels = missing.sorted()
    }
}
