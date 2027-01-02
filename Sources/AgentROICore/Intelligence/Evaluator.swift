import Foundation

public enum Confidence: Int, Codable, Sendable, Comparable {
    case low, medium, high
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var title: String { ["Low", "Medium", "High"][rawValue] }
}
public enum LimitRisk: String, Codable, Sendable {
    case low, moderate, high, exceeded, unknown
    public var title: String { self == .exceeded ? "Will hit limits" : rawValue.capitalized }
    static func at(_ utilisation: Double) -> LimitRisk { utilisation > 1 ? .exceeded : utilisation > 0.85 ? .high : utilisation > 0.6 ? .moderate : .low }
}
public enum Verdict: String, Codable, Sendable {
    case covers, coversWithExtra, falls, trialNeeded, missingData, missingFeature, priceUnknown
    public var title: String {
        switch self {
        case .covers: "Covers your workload"
        case .coversWithExtra: "Covers it with extra charges"
        case .falls: "Too small"
        case .trialNeeded: "Trial needed"
        case .missingData: "Not enough data"
        case .missingFeature: "Missing a must-have"
        case .priceUnknown: "Price unknown"
        }
    }
    public var isProven: Bool { self == .covers || self == .coversWithExtra }
}

public struct CoverageLine: Identifiable, Hashable, Sendable {
    public enum Basis: String, Sendable { case observed, multiple, tokenPrices, idle, unknown, missing }
    public var provider: ProviderID
    public var id: ProviderID { provider }
    /// Share of the plan this part would use at the chosen workload. Above 1 means it doesn't fit. Nil means unknown.
    public var utilisation: Double?
    public var basis: Basis
    public var explanation: String
}

public struct TrialStep: Hashable, Sendable, Identifiable { public var id: Int; public var text: String }

public struct PlanEvaluation: Identifiable, Sendable {
    public var plan: Plan
    public var id: String { plan.id }
    public var cost: CostBreakdown?
    public var currentMonthly: Decimal
    /// Expected charges beyond the plan price. Nil means unknown. With `isPartial` it is the least they could be.
    public var extraMonthly: Decimal?
    public var lines: [CoverageLine]
    /// Share of the plan's limit that the measurable work would use. With `isPartial` the true figure is at least this.
    public var utilisation: Double?
    /// Some of the work can't be expressed in this plan's units, so only a lower bound exists.
    public var isPartial: Bool
    public var verdict: Verdict
    public var risk: LimitRisk
    public var confidence: Confidence
    public var missingMandatory: [Capability]
    public var unverifiedMandatory: [Capability]
    public var gained: [Capability]
    public var lost: [Capability]
    /// False while it isn't known which plans someone has. Nothing can then be called a gain, and losses may be incomplete.
    public var knowsCurrentPlans: Bool
    public var fit: Double
    public var notes: [String]
    public var evidence: [SourceRef]
    public var isCurrent: Bool

    public var proposedMonthly: Decimal? { cost.map { $0.total + (extraMonthly ?? 0) } }
    public var savings: Savings? { proposedMonthly.map { Savings(current: currentMonthly, proposed: $0) } }
    /// Workload covered, 0...1. Nil when it can't be established.
    public var coverage: Double? { isPartial ? nil : utilisation.map { $0 <= 1 ? 1 : 1 / $0 } }
    public var unmeasured: [ProviderID] { lines.filter { $0.utilisation == nil && $0.basis != .observed }.map(\.provider) }
    /// Ordering for plans that need a trial. A ranking of what to test first, not a claim that it will work.
    var promise: Double { fit * (utilisation.map { 1 - min(0.3, max(0, $0 - 0.6) * 0.6) } ?? 0.9) - 0.1 * Double(unverifiedMandatory.count) }
    public func fits(_ budget: Decimal) -> Bool { proposedMonthly.map { $0 <= budget } ?? false }
    public var isPurchasable: Bool { plan.legacyNote == nil || isCurrent }
}

public struct ReplayDay: Identifiable, Hashable, Sendable {
    public var date: Date
    /// Share of the plan's allowance used: cumulative for monthly credits, same-day peak for rolling limits.
    public var level: Double?
    public var id: Date { date }
}
public struct Replay: Sendable {
    public var days: [ReplayDay]
    public var isCumulative: Bool
    public var runsOut: Date?
    public var summary: String
}

/// Something that stands between us and a definite answer, with the one action that fixes it.
public struct EvidenceGap: Identifiable, Hashable, Sendable {
    public enum Fix: String, Sendable { case allocate, connectClaude, enableLimits, connectCopilot, connectCodex, importCursor, pickPlan, exclude, wait, none }
    public var id: String, title: String, detail: String, fix: Fix, provider: ProviderID?
}

public struct Evaluator: Sendable {
    public let profile: WorkloadProfile, catalog: CatalogState, subscriptions: [Subscription], cost: CostEngine
    public let budget: Decimal, requirements: [Capability: Requirement], readings: [QuotaReading], now: Date, clock: LocalClock
    public let currentMonthly: Decimal
    public let required: [ProviderID]
    public let gaps: [EvidenceGap]
    private let priced: [ProviderID: [PriceTable.ID: PricedWorkload]]
    private let currentCapabilities: Set<Capability>
    private let knowsCurrentPlans: Bool
    /// Features an employer's plan keeps providing whatever happens to the personal ones.
    private let sponsoredCapabilities: Set<Capability>
    private let currentPlans: [ProviderID: Plan]

    /// Below this many observed days nothing is extrapolated to a month.
    static let minimumDays = 7, solidDays = 21

    public init(profile: WorkloadProfile, catalog: CatalogState, subscriptions: [Subscription], cost: CostEngine, budget: Decimal,
                requirements: [Capability: Requirement] = Requirement.defaults, excluded: Set<ProviderID> = [], readings: [QuotaReading] = [], now: Date, clock: LocalClock = .india) {
        self.profile = profile; self.catalog = catalog; self.cost = cost; self.budget = budget; self.requirements = requirements
        self.readings = readings; self.now = now; self.clock = clock
        let active = subscriptions.filter(\.isActive), personal = active.filter { $0.sponsor == .personal }
        self.subscriptions = active
        currentMonthly = cost.personalMonthly(active)
        let employerOnly = Set(active.filter { $0.sponsor == .employer }.map(\.provider)).subtracting(personal.map(\.provider))
        // Work done on an employer's plan isn't yours to move, so it stays out of the comparison.
        let used = profile.providers.filter { $0.value.activeDays > 0 && !employerOnly.contains($0.key) }.keys
        let required = Set(personal.filter { !$0.isPlaceholder }.map(\.provider)).union(used).subtracting(excluded).sorted { $0.rawValue < $1.rawValue }
        self.required = required
        var plans: [ProviderID: Plan] = [:]
        for subscription in personal { if let plan = catalog.plan(subscription.planID) { plans[subscription.provider] = plan } }
        currentPlans = plans
        knowsCurrentPlans = active.allSatisfy { catalog.plan($0.planID) != nil }
        currentCapabilities = Set(Capability.allCases.filter { capability in plans.values.contains { $0.fact(capability).isAvailable } })
        let sponsored = active.filter { $0.sponsor == .employer }.compactMap { catalog.plan($0.planID) }
        sponsoredCapabilities = Set(Capability.allCases.filter { capability in sponsored.contains { $0.fact(capability).isAvailable } })
        priced = Dictionary(uniqueKeysWithValues: required.map { id in
            (id, profile.workload(id).map { work in catalog.tables.reduce(into: [:]) { $0[$1.id] = PricedWorkload(work, table: $1) } } ?? [:])
        })
        gaps = Self.findGaps(personal: personal, profile: profile, plans: plans, catalog: catalog, required: required)
    }

    private static func findGaps(personal: [Subscription], profile: WorkloadProfile, plans: [ProviderID: Plan], catalog: CatalogState, required: [ProviderID]) -> [EvidenceGap] {
        var gaps: [EvidenceGap] = []
        if let pool = personal.first(where: \.isPlaceholder) {
            gaps.append(.init(id: "pool", title: "\(INRFormat.string(pool.price.amount)) a month isn't assigned to a subscription", detail: "Say which subscriptions make up your combined amount so each can be compared.", fix: .allocate, provider: nil))
        }
        for id in required {
            let name = catalog.descriptor(id).name, work = profile.workload(id)
            let fix: EvidenceGap.Fix = switch id { case .anthropic: .connectClaude; case .copilot: .connectCopilot; case .openAI: .connectCodex; case .cursor: .importCursor; default: .none }
            if work == nil || (work!.observedDays == 0 && work!.quotaPeaks.isEmpty) {
                gaps.append(.init(id: "usage-\(id.rawValue)", title: "No usage data for \(name)", detail: fix == .none ? "There's no automatic source for \(name), so its share of your work is unknown." : "Until it's connected, its share of your work is unknown.", fix: fix, provider: id))
            } else if let work, work.observedDays < 14, work.observedDays > 0 {
                gaps.append(.init(id: "days-\(id.rawValue)", title: "Only \(work.observedDays) of 30 days seen for \(name)", detail: "Two weeks is the minimum for a dependable answer. It fills in as you work.", fix: .wait, provider: id))
            }
            if id == .anthropic, let work, work.activeDays > 0, work.quotaPeaks.isEmpty {
                gaps.append(.init(id: "limits-anthropic", title: "Claude's limit percentages aren't being read", detail: "Tokens alone can't show how close you are to a Claude limit. Turn on limit tracking to record the official percentages.", fix: .enableLimits, provider: id))
            }
            if id != .anthropic, let work, work.activeDays > 0 || !work.quotaPeaks.isEmpty, !work.isPriceable {
                gaps.append(.init(id: "units-\(id.rawValue)", title: "\(name) usage can't be compared with other plans", detail: "It reports percentages or daily totals, not tokens by model. If you could manage without it, leave it out of the comparison.", fix: .exclude, provider: id))
            }
            if plans[id] == nil, personal.contains(where: { $0.provider == id }) {
                gaps.append(.init(id: "plan-\(id.rawValue)", title: "Choose which \(name) plan you have", detail: "The plan sets your limits and what you would give up by leaving it.", fix: .pickPlan, provider: id))
            }
        }
        return gaps
    }

    // MARK: One plan

    public func evaluate(_ plan: Plan, scale: Double = 1) -> PlanEvaluation {
        let price = plan.monthlyPrice, breakdown = price.flatMap { cost.monthly($0.money, cycle: $0.cycle, tax: $0.tax) }
        let isCurrent = subscriptions.contains { $0.planID == plan.id && $0.sponsor == .personal }
        var lines = required.map { line(for: $0, on: plan, scale: scale, isCurrent: isCurrent) }, notes: [String] = []
        var extra: Decimal? = nil, utilisation: Double? = nil

        let known = lines.compactMap(\.utilisation), isPartial = lines.contains { $0.utilisation == nil && $0.basis != .observed }
        if !known.isEmpty {
            if case .metered(let included, _, let overage) = plan.allowance, included > 0 {
                // One credit pool has to hold everything at once, so parts are added up before comparing.
                let total = known.reduce(0, +), over = max(0, total - 1)
                utilisation = total
                if over == 0 { extra = isPartial ? nil : 0 } else if overage { extra = cost.monthly(.usd(included * Decimal(over)), tax: price?.tax ?? .unspecified)?.total }
            } else {
                utilisation = known.max(); extra = isPartial ? nil : 0
            }
        }

        let mandatory = Capability.allCases.filter { requirements[$0] == .mandatory }
        let missing = mandatory.filter { plan.fact($0).level == .no }, unverified = mandatory.filter { plan.fact($0).level == .unverified }
        let lost = currentCapabilities.subtracting(sponsoredCapabilities).filter { !plan.fact($0).isAvailable }.sorted { $0.weight > $1.weight }
        let gained = !knowsCurrentPlans ? [] : Capability.allCases.filter { plan.fact($0).isAvailable && !currentCapabilities.contains($0) && !sponsoredCapabilities.contains($0) }.sorted { $0.weight > $1.weight }

        let verdict: Verdict
        if breakdown == nil { verdict = .priceUnknown }
        else if !missing.isEmpty { verdict = .missingFeature }
        else if let utilisation, utilisation > 1, extra == nil || extra == 0 { verdict = .falls; extra = nil }   // The measurable part alone is already too much.
        else if lines.allSatisfy({ $0.basis == .missing }) { verdict = .missingData }
        else if !isPartial { verdict = (utilisation ?? 0) <= 1 ? .covers : .coversWithExtra; if utilisation == nil { extra = 0 } }
        else { verdict = .trialNeeded }

        if breakdown?.taxAssumed == true, !plan.isFree { notes.append("The source doesn't say whether tax is included, so \(Self.percent(cost.policy.taxRate.double)) was added to be safe.") }
        if plan.isStale(now: now) { notes.append("This price was last confirmed on \(clock.format(plan.verifiedAt, "d MMM yyyy")).") }
        if plan.verification == .ambiguous { notes.append("The latest check couldn't confirm this plan. Open the source before relying on it.") }
        if plan.fact(.claudeCode).level != .yes, plan.fact(.claudeModels).isAvailable, currentCapabilities.contains(.claudeCode) {
            notes.append("It offers Claude models, but not Claude Code. Your hooks, skills and subagents wouldn't carry over.")
        }
        if let legacy = plan.legacyNote { notes.append(legacy) }
        for leaving in currentPlans.values where leaving.id != plan.id { if let note = leaving.legacyNote { notes.append("Leaving \(leaving.name): \(note)") } }
        notes += plan.caveats

        let weights = Capability.allCases.filter { requirements[$0] != .ignored }
        let fit = weights.reduce(0) { $0 + $1.weight * (plan.fact($1).level == .yes ? 1 : plan.fact($1).level == .limited ? 0.5 : 0) } / max(1, weights.reduce(0) { $0 + $1.weight })
        var evidence = plan.sources
        if case .metered(_, let id, _) = plan.allowance, let table = catalog.table(id), !evidence.contains(table.source) { evidence.append(table.source) }

        return PlanEvaluation(plan: plan, cost: breakdown, currentMonthly: currentMonthly, extraMonthly: extra, lines: lines, utilisation: utilisation, isPartial: isPartial, verdict: verdict,
                              risk: isPartial && (utilisation ?? 0) <= 0.85 ? .unknown : utilisation.map(LimitRisk.at) ?? .unknown,
                              confidence: confidence(plan, lines: lines, unverified: unverified, isKnown: !isPartial && !lines.isEmpty),
                              missingMandatory: missing, unverifiedMandatory: unverified, gained: gained, lost: lost, knowsCurrentPlans: knowsCurrentPlans, fit: fit, notes: notes, evidence: evidence, isCurrent: isCurrent)
    }

    public func all(scale: Double = 1) -> [PlanEvaluation] { catalog.plans.map { evaluate($0, scale: scale) } }

    private func line(for id: ProviderID, on plan: Plan, scale: Double, isCurrent: Bool) -> CoverageLine {
        let name = catalog.descriptor(id).name
        func make(_ utilisation: Double?, _ basis: CoverageLine.Basis, _ text: String) -> CoverageLine { .init(provider: id, utilisation: utilisation, basis: basis, explanation: text) }
        guard let work = profile.workload(id), work.observedDays > 0 || !work.quotaPeaks.isEmpty else { return make(nil, .missing, "No usage data for \(name) yet.") }
        if work.activeDays == 0, work.quotaPeaks.values.allSatisfy({ $0 == 0 }), work.observedDays >= Self.minimumDays { return make(0, .idle, "\(name) wasn't used in the \(work.observedDays) days observed.") }

        switch plan.allowance {
        case .metered(let included, let tableID, _) where included > 0:
            guard work.observedDays >= Self.minimumDays else { return make(nil, .unknown, "Needs at least \(Self.minimumDays) observed days. \(name) has \(work.observedDays).") }
            let month = Decimal(WorkloadProfile.windowDays) / Decimal(work.observedDays)
            if id == .copilot, plan.provider == .copilot, let credits = work.credits {
                let need = credits / 100 * month
                return make((need / included).double * scale, .observed, "\(name) used \(INRFormat.string((credits * month).rounded(0), symbol: false)) AI credits in 30 days.")
            }
            guard let value = priced[id]?[tableID] else { return make(nil, .unknown, "\(name) doesn't report tokens by model, so its work can't be priced here.") }
            guard value.unpricedShare <= 0.02 else {
                return make(nil, .unknown, "\(Self.percent(value.unpricedShare)) of \(name) tokens used models without a published price here (\(value.unpricedModels.prefix(3).map(ModelKey.display).joined(separator: ", "))).")
            }
            let need = value.total * month
            return make((need / included).double * scale, .tokenPrices, "\(name) work would use \(USDFormat.string(need * Decimal(scale), fraction: 0)) a month at \(catalog.descriptor(plan.provider).name)'s token prices, against \(USDFormat.string(included)) included.")
        case .relative(let family, let weekly, let fiveHour):
            if plan.provider == id, let current = currentPlans[id], case .relative(family, let nowWeekly, let nowFive) = current.allowance, let peak = work.quotaPeaks[.weekly] {
                var levels = [peak / 100 * (nowWeekly / weekly).double * scale]
                if let fiveHour {
                    guard let nowFive, let burst = work.quotaPeaks[.fiveHour] else { return make(nil, .unknown, "No 5-hour readings yet, so short bursts can't be checked.") }
                    levels.append(burst / 100 * (nowFive / fiveHour).double * scale)
                }
                let top = levels.max() ?? 0
                return make(top, isCurrent ? .observed : .multiple, isCurrent ? "Your highest reading was \(Int(peak.rounded()))% of the weekly limit." : "Your highest reading on \(current.name), rescaled by the published multiple, is \(Self.percent(top)) of this plan's limit.")
            }
            return make(nil, .unknown, plan.provider == id ? "Needs your current plan and its limit readings." : "\(name) work can't be converted into this plan's limits.")
        default:
            // Known to work today, though nobody can say how close to the limit it is.
            if isCurrent, plan.provider == id, scale <= 1 { return make(nil, .observed, "You already do this work on this plan. It doesn't publish how much of the limit you use.") }
            return make(nil, .unknown, plan.provider == id ? "This plan's limit isn't published in comparable units." : "\(name) work can't be converted into this plan's limits.")
        }
    }

    private func confidence(_ plan: Plan, lines: [CoverageLine], unverified: [Capability], isKnown: Bool) -> Confidence {
        guard isKnown else { return .low }
        let days = lines.compactMap { profile.workload($0.provider)?.observedDays }.min() ?? 0
        var level = days >= Self.solidDays ? 2 : days >= 14 ? 1 : 0
        // Logs show only this Mac, and multiples describe averages: neither deserves full confidence.
        if lines.contains(where: { $0.basis == .tokenPrices || $0.basis == .multiple }) { level = min(level, 1) }
        if plan.isStale(now: now) || plan.verification == .ambiguous || !unverified.isEmpty { level -= 1 }
        return Confidence(rawValue: max(0, level)) ?? .low
    }

    // MARK: Replay

    public func replay(_ plan: Plan, scale: Double = 1) -> Replay {
        let first = profile.today - WorkloadProfile.windowDays + 1, range = first...profile.today
        switch plan.allowance {
        case .metered(let included, let table, _) where included > 0:
            let loads: [[Int: Decimal]] = required.compactMap { id in
                if id == .copilot, plan.provider == .copilot, let work = profile.workload(id), work.credits != nil { return work.days.compactMapValues { $0.credits.map { $0 / 100 } } }
                return priced[id]?[table].flatMap { $0.unpricedShare <= 0.02 ? $0.perDay : nil }
            }
            guard !loads.isEmpty else { break }
            let observedFrom = profile.today - (required.compactMap { profile.workload($0)?.observedDays }.min() ?? 0) + 1
            var used: Decimal = 0, runsOut: Date?
            let days = range.map { day -> ReplayDay in
                let date = clock.startOfDay(day)
                guard day >= observedFrom else { return ReplayDay(date: date, level: nil) }
                used += loads.reduce(0) { $0 + ($1[day] ?? 0) } * Decimal(scale)
                let level = (used / included).double
                if level > 1, runsOut == nil { runsOut = date }
                return ReplayDay(date: date, level: level)
            }
            let partial = loads.count < required.count ? " Work that can't be priced isn't included." : ""
            return Replay(days: days, isCumulative: true, runsOut: runsOut, summary: (runsOut.map { "Credits would have run out on \(clock.format($0, "d MMM"))." } ?? "Credits would have lasted all 30 days.") + partial)
        case .relative(let family, let weekly, let fiveHour):
            guard let current = currentPlans[plan.provider], case .relative(family, let nowWeekly, let nowFive) = current.allowance, !readings.isEmpty else { break }
            // Worked out once: dividing decimals for every reading took most of the time this needs.
            let weeklyRatio = (nowWeekly / weekly).double, fiveRatio = fiveHour.flatMap { target in nowFive.map { ($0 / target).double } }
            var peaks: [Int: Double] = [:]
            for reading in readings where reading.provider == plan.provider {
                let day = clock.dayIndex(reading.observedAt)
                let ratio = reading.window == .weekly ? weeklyRatio : reading.window == .fiveHour ? fiveRatio : nil
                if let ratio { peaks[day] = max(peaks[day] ?? 0, reading.usedPercent / 100 * ratio * scale) }
            }
            guard !peaks.isEmpty else { break }
            let over = peaks.filter { $0.value > 1 }.count
            return Replay(days: range.map { ReplayDay(date: clock.startOfDay($0), level: peaks[$0]) }, isCumulative: false, runsOut: nil,
                          summary: over == 0 ? "No day would have reached a limit, based on recorded percentages." : "You would have hit a limit on \(over) \(over == 1 ? "day" : "days").")
        default: break
        }
        return Replay(days: range.map { ReplayDay(date: clock.startOfDay($0), level: nil) }, isCumulative: false, runsOut: nil, summary: "This plan's limits can't be compared with your usage, so a replay would be a guess.")
    }

    // MARK: Trial

    /// A concrete test, sized from this person's own numbers.
    public func trial(for evaluation: PlanEvaluation) -> [TrialStep] {
        let plan = evaluation.plan, name = catalog.descriptor(plan.provider).name
        var steps: [String] = []
        let price = evaluation.cost.map { INRFormat.string($0.total) } ?? "the price shown at checkout"
        steps.append(evaluation.isCurrent ? "You already have \(plan.name), so this test costs nothing." : plan.isFree ? "Sign up for \(plan.name). It's free." : "Buy one month of \(plan.name) for \(price). Choose monthly billing, not annual, and keep your current plans running.")
        let busiest = busiestWeek()
        steps.append("Pick a normal week, not a quiet one." + (busiest.map { " Your busiest recent week used \(TokenFormat.string($0)) tokens, not counting cache reads." } ?? ""))
        let others = required.filter { $0 != plan.provider }.map { catalog.descriptor($0).name }
        steps.append("For seven days, do the work you'd normally do in \(others.isEmpty ? "your current tools" : Phrase.list(others)) with \(name) instead. Include one Blazor or .NET change that spans several projects and one long agent run.")
        if let burst = profile.bursts.max(by: { $0.tokens.fresh < $1.tokens.fresh }), burst.requests > 20 {
            steps.append("Repeat your heaviest 5-hour stretch: about \(burst.requests) requests\(burst.sessions > 1 ? " across \(burst.sessions) sessions" : ""). That is where short limits show up.")
        }
        steps.append("On day seven, open \(name)'s usage page. It passes if you used 80% or less and were never blocked. At 100% or blocked, it's too small.")
        if let legacy = evaluation.lines.isEmpty ? nil : currentPlans.values.first(where: { $0.legacyNote != nil && $0.id != plan.id }) { steps.append("Don't cancel \(legacy.name) during the test. You may not be able to buy it again.") }
        return steps.enumerated().map { TrialStep(id: $0.offset + 1, text: $0.element) }
    }

    func busiestWeek() -> Int? {
        let first = profile.today - WorkloadProfile.windowDays + 1
        let daily = (first...profile.today).map { day in required.reduce(0) { $0 + (profile.workload($1)?.days[day]?.tokens.fresh ?? 0) } }
        guard daily.contains(where: { $0 > 0 }) else { return nil }
        return (0...(daily.count - 7)).map { daily[$0..<($0 + 7)].reduce(0, +) }.max()
    }
    static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}
