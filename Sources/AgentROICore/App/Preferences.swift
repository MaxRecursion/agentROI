import Foundation

public enum AlertKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case betterPlan, savings, limit, reset, underused, renewal, price
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .betterPlan: "A better subscription appears"
        case .savings: "Meaningful monthly savings"
        case .limit: "Approaching a usage limit"
        case .reset: "A limit you were close to resets"
        case .underused: "A subscription goes underused"
        case .renewal: "A renewal is coming up"
        case .price: "A plan's price or limits change"
        }
    }
}

public struct AlertPreferences: Codable, Hashable, Sendable {
    public var enabled: Set<AlertKind> = Set(AlertKind.allCases)
    public var limitThreshold: Double = 80
    public var renewalLeadDays = 3
    public var minimumSaving: Decimal = 250
    public init() {}
}

public struct Preferences: Codable, Hashable, Sendable {
    public enum Appearance: String, Codable, CaseIterable, Sendable, Identifiable { case system, light, dark; public var id: String { rawValue } }
    public var budget: Decimal = 4_954
    public var requirements: [Capability: Requirement] = Requirement.defaults
    /// Subscriptions whose work the person could do without. Their usage stays visible but isn't required of a replacement.
    public var excludedProviders: Set<ProviderID> = []
    public var policy = CostPolicy(rate: SeedCatalog.rate)
    public var hoursSaved: Decimal?
    public var hourlyValue: Decimal?
    public var alerts = AlertPreferences()
    public var alertsSeenAt: Date?
    public var appearance: Appearance = .system
    public var hasOnboarded = false

    // Connections are off until the person turns each one on.
    public var claudeEnabled = false
    public var claudeFolder: String?
    public var codexEnabled = false
    public var codexPath: String?
    public var copilotEnabled = false
    public var copilotLogin: String?
    public var watchedFolder: String?
    /// Weekly reading of public pricing pages. No account data is involved.
    public var marketEnabled = true
    /// Shows the tightest Claude limit next to the menu bar icon.
    public var menuBarShowsLimit = true
    public init() {}

    /// Reads settings saved by any version. Anything that version didn't know about keeps its default.
    public init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws { if let found = try saved.decodeIfPresent(T.self, forKey: key) { value = found } }
        try read(.budget, &budget); try read(.requirements, &requirements); try read(.excludedProviders, &excludedProviders); try read(.policy, &policy)
        try read(.hoursSaved, &hoursSaved); try read(.hourlyValue, &hourlyValue)
        try read(.alerts, &alerts); try read(.alertsSeenAt, &alertsSeenAt); try read(.appearance, &appearance); try read(.hasOnboarded, &hasOnboarded)
        try read(.claudeEnabled, &claudeEnabled); try read(.claudeFolder, &claudeFolder); try read(.codexEnabled, &codexEnabled); try read(.codexPath, &codexPath)
        try read(.copilotEnabled, &copilotEnabled); try read(.copilotLogin, &copilotLogin); try read(.watchedFolder, &watchedFolder)
        try read(.marketEnabled, &marketEnabled); try read(.menuBarShowsLimit, &menuBarShowsLimit)
    }
}

/// State of one connection, as shown next to its data.
public struct ConnectionStatus: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable { case off, ok, failed }
    public var state: State = .off
    public var lastSuccess: Date?
    public var message: String?
    public var coverage = Coverage()
    public init(state: State = .off, lastSuccess: Date? = nil, message: String? = nil, coverage: Coverage = .init()) {
        self.state = state; self.lastSuccess = lastSuccess; self.message = message; self.coverage = coverage
    }
}
