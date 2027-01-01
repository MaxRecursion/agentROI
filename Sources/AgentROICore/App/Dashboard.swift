import Foundation

/// Copilot credits in the current billing month, which runs on UTC.
public struct CreditUsage: Hashable, Sendable {
    public var used: Decimal, included: Decimal?, billedUSD: Decimal?, resetsAt: Date
    public var share: Double? { included.flatMap { $0 > 0 ? (used / $0).double : nil } }
    public var remaining: Decimal? { included.map { max(0, $0 - used) } }
}

/// One consistent picture, computed off the main thread from stored facts. Views only read it.
public struct Dashboard: Sendable {
    public struct Input: Sendable {
        public var subscriptions: [Subscription], invoices: [Invoice], events: [UsageEvent], readings: [QuotaReading]
        public var coverage: [ProviderID: Coverage], catalog: CatalogState, preferences: Preferences, now: Date, clock: LocalClock
        public init(subscriptions: [Subscription], invoices: [Invoice] = [], events: [UsageEvent] = [], readings: [QuotaReading] = [], coverage: [ProviderID: Coverage] = [:],
                    catalog: CatalogState, preferences: Preferences = .init(), now: Date, clock: LocalClock = .india) {
            self.subscriptions = subscriptions; self.invoices = invoices; self.events = events; self.readings = readings; self.coverage = coverage
            self.catalog = catalog; self.preferences = preferences; self.now = now; self.clock = clock
        }
    }
    public var evaluator: Evaluator
    public var report: Report
    public var spend: SpendSummary
    public var usage: UsageAnalytics
    public var byProvider: [ProviderID: UsageAnalytics]
    public var productivity: Productivity?
    /// Nil until Copilot reports credits.
    public var copilot: CreditUsage?
    public var catalog: CatalogState
    public var now: Date

    public init(_ input: Input) {
        let cost = CostEngine(policy: input.preferences.policy)
        let profile = WorkloadProfile.build(events: input.events, readings: input.readings, coverage: input.coverage, now: input.now, clock: input.clock)
        evaluator = Evaluator(profile: profile, catalog: input.catalog, subscriptions: input.subscriptions, cost: cost, budget: input.preferences.budget,
                              requirements: input.preferences.requirements, excluded: input.preferences.excludedProviders, readings: input.readings, now: input.now, clock: input.clock)
        report = evaluator.report()
        spend = SpendSummary.compute(subscriptions: input.subscriptions, invoices: input.invoices, events: input.events, cost: cost, now: input.now, clock: input.clock)
        usage = UsageAnalytics.compute(input.events, tables: input.catalog.tables, now: input.now, clock: input.clock)
        byProvider = Dictionary(uniqueKeysWithValues: Set(input.events.map(\.provider)).map { ($0, UsageAnalytics.compute(input.events, provider: $0, tables: input.catalog.tables, now: input.now, clock: input.clock)) })
        productivity = Productivity(hoursSaved: input.preferences.hoursSaved, hourlyValue: input.preferences.hourlyValue, monthlyCost: spend.monthly)
        catalog = input.catalog; now = input.now
        let month = LocalClock.utc.monthInterval(containing: input.now)
        let credits = input.events.filter { $0.provider == .copilot && $0.credits != nil }, current = credits.filter { month.contains($0.timestamp) }
        if !credits.isEmpty {
            let plan = input.subscriptions.first { $0.provider == .copilot && $0.isActive }.flatMap { input.catalog.plan($0.planID) }
            var included: Decimal?
            if case .metered(let usd, _, _)? = plan?.allowance { included = usd * 100 }
            let billed = current.compactMap(\.billedUSD)
            copilot = CreditUsage(used: current.reduce(0) { $0 + ($1.credits ?? 0) }, included: included, billedUSD: billed.isEmpty ? nil : billed.reduce(0, +), resetsAt: BillingCalendar.copilotReset(after: input.now))
        }
    }

    /// Estimated share of the monthly bill that buys allowance nobody uses. Nil until at least one subscription can be measured.
    public var estimatedWaste: Decimal? {
        let known = report.insights.compactMap(\.unusedValue)
        return known.isEmpty ? nil : known.reduce(0, +)
    }
    public var costPerActiveDay: Decimal? { perMonth(evaluator.profile.activeDays) }
    public var costPerSession: Decimal? { perMonth(usage.sessions) }
    private func perMonth(_ count: Int) -> Decimal? {
        let observed = evaluator.profile.observedDays
        guard observed >= 7, count > 0 else { return nil }
        return (spend.monthly * Decimal(observed) / 30 / Decimal(count)).rounded(0)
    }
    public var potentialSaving: Savings? {
        guard let id = report.headline.planID, let evaluation = report.evaluation(id), let saving = evaluation.savings, saving.monthly > 0 else { return nil }
        return saving
    }
}
