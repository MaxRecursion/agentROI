import Foundation

public struct ExchangeRate: Codable, Hashable, Sendable {
    public var inrPerUSD: Decimal
    public var date: Date
    public var source: String
    public init(inrPerUSD: Decimal, date: Date, source: String) { self.inrPerUSD = inrPerUSD; self.date = date; self.source = source }
}

/// Assumptions that turn a list price into what lands on an Indian card statement. All user-editable.
public struct CostPolicy: Codable, Hashable, Sendable {
    public var rate: ExchangeRate?
    public var taxRate: Decimal
    public var foreignFeeRate: Decimal
    public init(rate: ExchangeRate?, taxRate: Decimal = Decimal(18) / 100, foreignFeeRate: Decimal = Decimal(35) / 1000) {
        self.rate = rate; self.taxRate = taxRate; self.foreignFeeRate = foreignFeeRate
    }
}

public struct CostBreakdown: Hashable, Sendable {
    public var base: Decimal, tax: Decimal, foreignFee: Decimal
    /// True when the source did not say whether tax is included and we added it to stay conservative.
    public var taxAssumed: Bool
    public var total: Decimal { (base + tax + foreignFee).rounded() }
}

public struct CostEngine: Sendable {
    public var policy: CostPolicy
    public init(policy: CostPolicy) { self.policy = policy }

    /// Monthly rupee cost. Nil when a USD price has no exchange rate: unknown stays unknown.
    public func monthly(_ price: Money, cycle: BillingCycle = .monthly, tax: TaxTreatment) -> CostBreakdown? {
        let perMonth = price.amount / Decimal(cycle.months)
        let taxFactor = tax == .inclusive ? 0 : policy.taxRate
        switch price.currency {
        case .inr:
            return CostBreakdown(base: perMonth, tax: perMonth * taxFactor, foreignFee: 0, taxAssumed: tax == .unspecified)
        case .usd:
            guard let rate = policy.rate?.inrPerUSD, rate > 0 else { return nil }
            let base = perMonth * rate, taxed = base * taxFactor
            return CostBreakdown(base: base, tax: taxed, foreignFee: (base + taxed) * policy.foreignFeeRate, taxAssumed: tax == .unspecified)
        }
    }
    public func monthly(_ subscription: Subscription) -> CostBreakdown? {
        monthly(subscription.price, cycle: subscription.cycle, tax: subscription.tax)
    }

    /// What the person pays out of pocket each month. Employer plans and cancelled plans never count.
    public func personalMonthly(_ subscriptions: [Subscription]) -> Decimal {
        subscriptions.filter { $0.isActive && $0.sponsor == .personal }.reduce(0) { $0 + (monthly($1)?.total ?? 0) }
    }
    public func unpriced(_ subscriptions: [Subscription]) -> [Subscription] {
        subscriptions.filter { $0.isActive && $0.sponsor == .personal && monthly($0) == nil }
    }
}

public struct Savings: Hashable, Sendable {
    public var monthly: Decimal
    public var annual: Decimal { monthly * 12 }
    public init(current: Decimal, proposed: Decimal) { monthly = current - proposed }
}

public enum AllocationError: Error, Equatable, LocalizedError {
    case negative(String)
    case overAllocated(by: Decimal)
    public var errorDescription: String? {
        switch self {
        case .negative(let name): "\(name) can't be a negative amount."
        case .overAllocated(let extra): "You've assigned \(INRFormat.string(extra)) more than the combined total."
        }
    }
}

/// Splits one combined monthly amount across subscriptions. The sum of the result always equals the pool,
/// so moving money from the pool to a named subscription can never double-count it.
/// Every member counts at what it costs in rupees a month, whatever currency or cycle it is billed in.
public enum PoolAllocator {
    public static let placeholderID = UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!
    private static let rupeesOnly = CostEngine(policy: CostPolicy(rate: nil))

    public static func allocate(pool: Decimal, to members: [Subscription], cost: CostEngine? = nil, now: Date = Date()) throws -> [Subscription] {
        if let bad = members.first(where: { $0.price.amount < 0 }) { throw AllocationError.negative(bad.name) }
        let named = members.filter { !$0.isPlaceholder && $0.price.amount > 0 }
        let assigned = total(named, cost ?? rupeesOnly)
        guard assigned <= pool else { throw AllocationError.overAllocated(by: assigned - pool) }
        var result = named.map { member in var copy = member; copy.fromPool = true; return copy }
        let remainder = pool - assigned
        if remainder > 0 {
            result.append(Subscription(id: placeholderID, provider: .other, name: "AI plans, not split yet", price: .inr(remainder),
                                       fromPool: true, isPlaceholder: true, createdAt: now))
        }
        return result
    }

    private static func total(_ items: [Subscription], _ cost: CostEngine) -> Decimal { items.reduce(0) { $0 + (cost.monthly($1)?.total ?? 0) } }
    /// The combined amount: whatever is assigned plus whatever is still waiting to be.
    public static func pool(_ items: [Subscription], cost: CostEngine) -> Decimal { total(items.filter(\.fromPool), cost) }

    /// Adds or changes one subscription while the combined amount stays what it was. Changing the unassigned remainder itself changes the amount.
    public static func upserting(_ item: Subscription, in items: [Subscription], cost: CostEngine, now: Date = Date()) throws -> [Subscription] {
        var next = items
        if let index = next.firstIndex(where: { $0.id == item.id }) { next[index] = item } else { next.append(item) }
        return item.isPlaceholder ? next.filter { !$0.isPlaceholder || $0.price.amount > 0 } : try rebalance(next, pool: pool(items, cost: cost), cost: cost, now: now)
    }
    /// A removed member goes back to unassigned. Marking it cancelled is what lowers the total.
    public static func removing(_ id: UUID, from items: [Subscription], cost: CostEngine, now: Date = Date()) -> [Subscription] {
        let rest = items.filter { $0.id != id }
        guard id != placeholderID else { return rest }
        return (try? rebalance(rest, pool: pool(items, cost: cost), cost: cost, now: now)) ?? rest
    }
    private static func rebalance(_ items: [Subscription], pool: Decimal, cost: CostEngine, now: Date) throws -> [Subscription] {
        let outside = items.filter { !$0.fromPool }, members = items.filter { $0.fromPool && !$0.isPlaceholder }
        guard pool > 0 else { return outside + members }
        return outside + (try allocate(pool: pool, to: members, cost: cost, now: now))
    }
}

public enum BillingCalendar {
    /// Next charge strictly after `date`. Counts from the anchor each time, so 31 January gives 28 February and then 31 March.
    public static func nextRenewal(anchor: Date, cycle: BillingCycle, after date: Date, clock: LocalClock = .india) -> Date {
        let calendar = clock.calendar
        let elapsed = calendar.dateComponents([.month], from: anchor, to: date).month ?? 0
        var step = elapsed / cycle.months - 1
        while true {
            guard let candidate = calendar.date(byAdding: .month, value: step * cycle.months, to: anchor) else { return date }
            if candidate > date { return candidate }
            step += 1
        }
    }
    public static func previousRenewal(anchor: Date, cycle: BillingCycle, before date: Date, clock: LocalClock = .india) -> Date {
        let next = nextRenewal(anchor: anchor, cycle: cycle, after: date, clock: clock)
        let months = (clock.calendar.dateComponents([.month], from: anchor, to: next.addingTimeInterval(43_200)).month ?? 0) - cycle.months
        return clock.calendar.date(byAdding: .month, value: months, to: anchor) ?? date
    }
    public static func daysUntil(_ date: Date, from now: Date, clock: LocalClock = .india) -> Int {
        clock.dayIndex(date) - clock.dayIndex(now)
    }
    /// GitHub resets Copilot credits at 00:00:00 UTC on the first of each month, whatever the billing date.
    public static func copilotReset(after now: Date) -> Date { LocalClock.utc.monthInterval(containing: now).end }
}
