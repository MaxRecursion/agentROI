import Foundation

public enum BillingCycle: String, Codable, Sendable, CaseIterable, Identifiable {
    case monthly, annual
    public var id: String { rawValue }
    public var months: Int { self == .monthly ? 1 : 12 }
}

/// Whether a listed price already contains tax. `unspecified` is treated as exclusive so budgets err on the safe side.
public enum TaxTreatment: String, Codable, Sendable, CaseIterable { case inclusive, exclusive, unspecified }

public enum Sponsor: String, Codable, Sendable, CaseIterable, Identifiable {
    case personal, employer
    public var id: String { rawValue }
}

public struct Subscription: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var provider: ProviderID
    public var name: String
    /// Links to a catalogue plan, which is what makes allowance and multiplier maths possible.
    public var planID: String?
    public var sponsor: Sponsor
    /// Amount charged per billing cycle.
    public var price: Money
    public var cycle: BillingCycle
    public var tax: TaxTreatment
    /// Any past or future charge date; renewals are derived from it.
    public var billingAnchor: Date?
    public var isActive: Bool
    /// True while this amount is carved out of the combined onboarding pool.
    public var fromPool: Bool
    /// The not-yet-assigned remainder of the pool. Keeps the total right without inventing a provider.
    public var isPlaceholder: Bool
    public var createdAt: Date

    public init(id: UUID = UUID(), provider: ProviderID, name: String, planID: String? = nil, sponsor: Sponsor = .personal,
                price: Money, cycle: BillingCycle = .monthly, tax: TaxTreatment = .inclusive, billingAnchor: Date? = nil,
                isActive: Bool = true, fromPool: Bool = false, isPlaceholder: Bool = false, createdAt: Date = Date()) {
        self.id = id; self.provider = provider; self.name = name; self.planID = planID; self.sponsor = sponsor
        self.price = price; self.cycle = cycle; self.tax = tax; self.billingAnchor = billingAnchor; self.isActive = isActive
        self.fromPool = fromPool; self.isPlaceholder = isPlaceholder; self.createdAt = createdAt
    }
}

/// A charge that actually happened. `additional` is anything billed on top of the plan.
public struct Invoice: Identifiable, Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable { case manual, api, csv }
    public var id: String
    public var provider: ProviderID
    public var subscriptionID: UUID?
    public var date: Date
    public var base: Money
    public var additional: Money
    public var note: String
    public var source: Source

    public init(id: String = UUID().uuidString, provider: ProviderID, subscriptionID: UUID? = nil, date: Date,
                base: Money, additional: Money, note: String = "", source: Source = .manual) {
        self.id = id; self.provider = provider; self.subscriptionID = subscriptionID; self.date = date
        self.base = base; self.additional = additional; self.note = note; self.source = source
    }
}
