import Foundation

/// What the same tokens would have cost at published API prices. An estimate, kept apart from money actually spent.
public struct APIEquivalent: Sendable, Hashable {
    public var usd: Decimal = 0
    public var pricedTokens = 0, unpricedTokens = 0
    public var unpricedShare: Double { let all = pricedTokens + unpricedTokens; return all == 0 ? 0 : Double(unpricedTokens) / Double(all) }
    public var isEmpty: Bool { pricedTokens == 0 && usd == 0 }

    public static func tableID(for event: UsageEvent) -> PriceTable.ID? {
        if event.provider == .copilot { return .copilot }
        switch ModelKey.vendor(event.model ?? "") { case .anthropic: return .anthropic; case .openAI: return .openAI; default: return nil }
    }
    public static func cost(_ event: UsageEvent, tables: [PriceTable.ID: PriceTable]) -> Decimal? {
        // GitHub already reports credits at list price, which beats recomputing them.
        if event.provider == .copilot, let credits = event.credits { return credits / 100 }
        guard let tokens = event.tokens, let model = event.model, let id = tableID(for: event) else { return nil }
        return tables[id]?.rate(model, prompt: event.isDaily ? 100_000 : tokens.prompt)?.cost(tokens)
    }
    mutating func add(_ event: UsageEvent, tables: [PriceTable.ID: PriceTable]) {
        let count = event.tokens?.total ?? 0
        if let cost = Self.cost(event, tables: tables) { usd += cost; pricedTokens += count } else { unpricedTokens += count }
    }
}

/// Everything the Usage screen shows for one provider, or for all of them together.
public struct UsageAnalytics: Sendable {
    public struct Day: Identifiable, Hashable, Sendable {
        public var index: Int, date: Date
        public var tokens = TokenCounts(), requests = 0, sessions = 0
        public var credits: Decimal?
        public var apiUSD: Decimal?
        public var id: Int { index }
        public var isActive: Bool { tokens.total > 0 || requests > 0 || (credits ?? 0) > 0 }
    }
    public struct ModelShare: Identifiable, Hashable, Sendable {
        public var model: String, tokens: TokenCounts, requests: Int, credits: Decimal?, apiUSD: Decimal?, share: Double
        public var id: String { model }
        public var name: String { ModelKey.display(model) }
    }
    /// From the first observed day to today, without gaps. Days before the first one aren't zero, they're absent.
    public var days: [Day] = []
    public var models: [ModelShare] = []
    /// `hours[weekday][hour]`, Sunday first.
    public var hours: [[Int]] = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    public var hasHours = false
    public var bursts: [ActivityWindow] = []
    public var today = TokenCounts(), week = TokenCounts(), month = TokenCounts()
    public var sessions = 0, activeDays = 0
    public var apiEquivalent = APIEquivalent()
    public var currentStreak = 0
    public var isEmpty: Bool { days.isEmpty }

    /// - Parameter span: how many recent days the breakdowns cover. The day list always keeps the full history.
    public static func compute(_ events: [UsageEvent], provider: ProviderID? = nil, span: Int = 30, tables: [PriceTable], now: Date, clock: LocalClock = .india) -> UsageAnalytics {
        var out = UsageAnalytics()
        let prices = Dictionary(uniqueKeysWithValues: tables.map { ($0.id, $0) }), today = clock.dayIndex(now)
        var days: [Int: Day] = [:], daySessions: [Int: Set<String>] = [:], models: [String: ModelShare] = [:], sessions: Set<String> = [], recent: [UsageEvent] = []
        for event in events where (provider == nil || event.provider == provider) && event.timestamp <= now {
            let index = clock.dayIndex(event.timestamp)
            var day = days[index] ?? Day(index: index, date: clock.startOfDay(index))
            let cost = APIEquivalent.cost(event, tables: prices)
            if let tokens = event.tokens { day.tokens += tokens }
            if !event.isDaily { day.requests += 1 }
            if let id = event.sessionID { daySessions[index, default: []].insert(id) }
            if let credits = event.credits { day.credits = (day.credits ?? 0) + credits }
            if let cost { day.apiUSD = (day.apiUSD ?? 0) + cost }
            days[index] = day
            guard index > today - span else { continue }
            recent.append(event)
            out.apiEquivalent.add(event, tables: prices)
            if let id = event.sessionID { sessions.insert(id) }
            if let model = event.model {
                var share = models[model] ?? ModelShare(model: model, tokens: .init(), requests: 0, credits: nil, apiUSD: nil, share: 0)
                if let tokens = event.tokens { share.tokens += tokens }
                if !event.isDaily { share.requests += 1 }
                if let credits = event.credits { share.credits = (share.credits ?? 0) + credits }
                if let cost { share.apiUSD = (share.apiUSD ?? 0) + cost }
                models[model] = share
            }
            if !event.isDaily { out.hasHours = true; out.hours[clock.weekday(index)][clock.hour(event.timestamp)] += event.tokens?.fresh ?? 1 }
        }
        guard let first = days.keys.min() else { return out }
        out.days = (first...today).map { index in
            var day = days[index] ?? Day(index: index, date: clock.startOfDay(index))
            day.sessions = daySessions[index]?.count ?? 0
            return day
        }
        let total = models.values.reduce(0) { $0 + $1.tokens.total }
        out.models = models.values.map { var m = $0; m.share = total == 0 ? 0 : Double(m.tokens.total) / Double(total); return m }.sorted { ($0.tokens.total, $1.model) > ($1.tokens.total, $0.model) }
        func sum(_ count: Int) -> TokenCounts { out.days.suffix(count).reduce(TokenCounts()) { $0 + $1.tokens } }
        out.today = sum(1); out.week = sum(7); out.month = sum(30)
        out.sessions = sessions.count
        out.activeDays = out.days.suffix(span).filter(\.isActive).count
        out.bursts = Array(ActivityWindow.compute(recent.filter { !$0.isDaily }).sorted { $0.tokens.fresh > $1.tokens.fresh }.prefix(5))
        out.currentStreak = out.days.reversed().drop { !$0.isActive && $0.index == today }.prefix { $0.isActive }.count
        return out
    }
}

public struct Renewal: Identifiable, Hashable, Sendable {
    public var subscription: Subscription, date: Date, days: Int, amount: Decimal?
    public var id: UUID { subscription.id }
}
public struct MonthSpend: Identifiable, Hashable, Sendable {
    public var month: Date
    /// What invoices say. Nil when none were recorded for the month.
    public var invoiced: Decimal?
    /// Subscription prices for months since each one was added here.
    public var planned: Decimal?
    public var id: Date { month }
}

/// Real money only. Nothing in here is derived from tokens.
public struct SpendSummary: Sendable {
    public var monthly: Decimal = 0
    public var annual: Decimal { monthly * 12 }
    public var employerMonthly: Decimal = 0
    public var unpriced: [Subscription] = []
    public var renewals: [Renewal] = []
    public var history: [MonthSpend] = []
    /// Usage charges on top of subscriptions this month. Nil when no source reports them.
    public var additionalThisMonth: Decimal?
    /// Subscriptions plus extra usage continued at this month's pace.
    public var forecast: Decimal = 0

    public static func compute(subscriptions: [Subscription], invoices: [Invoice], events: [UsageEvent], cost: CostEngine, now: Date, clock: LocalClock = .india) -> SpendSummary {
        var out = SpendSummary()
        let active = subscriptions.filter(\.isActive)
        out.monthly = cost.personalMonthly(active)
        out.employerMonthly = active.filter { $0.sponsor == .employer }.reduce(0) { $0 + (cost.monthly($1)?.total ?? 0) }
        out.unpriced = cost.unpriced(active)
        out.renewals = active.compactMap { item in
            guard let anchor = item.billingAnchor, !item.isPlaceholder else { return nil }
            let date = BillingCalendar.nextRenewal(anchor: anchor, cycle: item.cycle, after: now, clock: clock)
            let amount = cost.monthly(item).map { item.sponsor == .personal ? $0.total * Decimal(item.cycle.months) : 0 }
            return Renewal(subscription: item, date: date, days: BillingCalendar.daysUntil(date, from: now, clock: clock), amount: amount)
        }.sorted { $0.date < $1.date }

        func rupees(_ money: Money, tax: TaxTreatment = .inclusive) -> Decimal { cost.monthly(money, tax: tax)?.total ?? 0 }
        let thisMonth = clock.monthInterval(containing: now)
        let extraInvoices = invoices.filter { thisMonth.contains($0.date) && $0.additional.amount > 0 }.reduce(Decimal(0)) { $0 + rupees($1.additional) }
        let employerProviders = Set(active.filter { $0.sponsor == .employer }.map(\.provider))
        let billed = events.filter { thisMonth.contains($0.timestamp) && $0.billedUSD != nil && !employerProviders.contains($0.provider) }
        if extraInvoices > 0 || !billed.isEmpty { out.additionalThisMonth = extraInvoices + rupees(.usd(billed.reduce(0) { $0 + ($1.billedUSD ?? 0) }), tax: .unspecified) }
        let elapsed = max(0.1, now.timeIntervalSince(thisMonth.start) / thisMonth.duration)
        out.forecast = out.monthly + ((out.additionalThisMonth ?? 0) / Decimal(elapsed)).rounded(0)

        var month = thisMonth.start
        for _ in 0..<12 {
            let interval = clock.monthInterval(containing: month), bills = invoices.filter { interval.contains($0.date) }
            let running = active.filter { $0.sponsor == .personal && $0.createdAt < interval.end }
            if !bills.isEmpty || !running.isEmpty {
                out.history.append(MonthSpend(month: interval.start, invoiced: bills.isEmpty ? nil : bills.reduce(0) { $0 + rupees($1.base) + rupees($1.additional) },
                                              planned: running.isEmpty ? nil : cost.personalMonthly(running)))
            }
            month = clock.monthInterval(containing: interval.start.addingTimeInterval(-86_400)).start
        }
        out.history.reverse()
        return out
    }
}

/// Only ever built from numbers the person typed in.
public struct Productivity: Hashable, Sendable {
    public var value: Decimal, cost: Decimal
    public var net: Decimal { value - cost }
    public var multiple: Decimal? { cost > 0 ? (value / cost).rounded(1) : nil }
    public init?(hoursSaved: Decimal?, hourlyValue: Decimal?, monthlyCost: Decimal) {
        guard let hoursSaved, let hourlyValue, hoursSaved > 0, hourlyValue > 0 else { return nil }
        value = hoursSaved * hourlyValue; cost = monthlyCost
    }
}
