import Foundation

public enum Capability: String, Codable, CaseIterable, Sendable, Identifiable, CodingKeyRepresentable {
    case claudeCode, terminalAgent, repoEditing, vsCode, jetBrains, visualStudio, codeCompletion
    case mcp, parallelAgents, cloudAgents, headless, claudeModels, openAIModels, geminiModels
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .claudeCode: "Claude Code itself"
        case .terminalAgent: "Terminal agent"
        case .repoEditing: "Repository-wide editing"
        case .vsCode: "VS Code"
        case .jetBrains: "JetBrains Rider"
        case .visualStudio: "Visual Studio"
        case .codeCompletion: "Inline completion"
        case .mcp: "MCP servers"
        case .parallelAgents: "Parallel agents"
        case .cloudAgents: "Cloud agents"
        case .headless: "Headless automation"
        case .claudeModels: "Claude models"
        case .openAIModels: "OpenAI models"
        case .geminiModels: "Gemini models"
        }
    }
    /// Why it matters for this workflow: C#/.NET, Blazor, React/TypeScript, DuckDB, Docker/Kubernetes, agents.
    public var relevance: String {
        switch self {
        case .claudeCode: "The product, with its hooks, skills and subagents. Claude models inside another tool don't count."
        case .terminalAgent: "Runs dotnet, npm, docker and kubectl for you."
        case .repoEditing: "Changes that span a .NET solution and its React front end."
        case .vsCode: "C# Dev Kit, React and TypeScript work."
        case .jetBrains: "The main full .NET and Blazor IDE on a Mac."
        case .visualStudio: "Native help for .NET work on Windows."
        case .codeCompletion: "Suggestions as you type."
        case .mcp: "Connects DuckDB, Docker, Kubernetes and internal services."
        case .parallelAgents: "Several agents working at once."
        case .cloudAgents: "Long tasks that keep running without your Mac."
        case .headless: "Scripted runs in CI and scheduled jobs."
        case .claudeModels: "Claude models, in any harness."
        case .openAIModels: "GPT and Codex models, in any harness."
        case .geminiModels: "Gemini models, in any harness."
        }
    }
    /// Relative importance when ranking otherwise equal plans.
    public var weight: Double {
        switch self {
        case .terminalAgent, .repoEditing: 5
        case .mcp, .parallelAgents, .headless: 4
        case .claudeCode, .vsCode, .jetBrains, .codeCompletion: 3
        case .visualStudio, .cloudAgents, .claudeModels: 2
        case .openAIModels, .geminiModels: 1
        }
    }
}

public enum Requirement: String, Codable, Sendable, CaseIterable, Identifiable {
    case mandatory, optional, ignored
    public var id: String { rawValue }
    public static let defaults: [Capability: Requirement] = Dictionary(uniqueKeysWithValues: Capability.allCases.map {
        ($0, [.terminalAgent, .repoEditing, .mcp].contains($0) ? .mandatory : [.openAIModels, .geminiModels, .visualStudio].contains($0) ? .ignored : .optional)
    })
}

public struct CapabilityFact: Codable, Hashable, Sendable {
    public enum Level: String, Codable, Sendable { case yes, limited, no, unverified }
    public var level: Level
    public var note: String?
    public init(_ level: Level, _ note: String? = nil) { self.level = level; self.note = note }
    public var isAvailable: Bool { level == .yes || level == .limited }
}

public struct SourceRef: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    public var url: URL
    public var id: URL { url }
    public init(_ title: String, _ url: String) { self.title = title; self.url = URL(string: url)! }
    public init(title: String, url: URL) { self.title = title; self.url = url }
}

public struct ListPrice: Codable, Hashable, Sendable {
    public var money: Money
    public var cycle: BillingCycle
    public var tax: TaxTreatment
    public init(_ money: Money, _ cycle: BillingCycle = .monthly, tax: TaxTreatment = .unspecified) { self.money = money; self.cycle = cycle; self.tax = tax }
}

/// How much a plan includes, in the only units the provider itself documents.
public enum Allowance: Codable, Hashable, Sendable {
    /// A dollar amount drawn down at published per-token prices.
    case metered(usd: Decimal, table: PriceTable.ID, overage: Bool)
    /// A published multiple of another plan in the same family. `fiveHour` is nil when there is no five-hour limit.
    case relative(family: String, weekly: Decimal, fiveHour: Decimal?)
    /// Published, but in units that can't be converted into tokens.
    case stated
    case unknown
}

public struct Plan: Identifiable, Codable, Hashable, Sendable {
    public enum Verification: String, Codable, Sendable { case verified, ambiguous, userEntered }
    public var id: String
    public var provider: ProviderID
    public var name: String
    public var prices: [ListPrice]
    public var allowance: Allowance
    public var allowanceNote: String
    public var capabilities: [Capability: CapabilityFact]
    /// Set when new customers can't buy the plan any more.
    public var legacyNote: String?
    public var caveats: [String]
    public var sources: [SourceRef]
    public var verifiedAt: Date
    public var verification: Verification
    /// The price the person actually sees at checkout. Always wins over list prices.
    public var checkoutPrice: ListPrice?
    public var contextNote: String?

    public init(id: String, provider: ProviderID, name: String, prices: [ListPrice], allowance: Allowance, allowanceNote: String,
                capabilities: [Capability: CapabilityFact] = [:], legacyNote: String? = nil, caveats: [String] = [], sources: [SourceRef],
                verifiedAt: Date, verification: Verification = .verified, contextNote: String? = nil) {
        self.id = id; self.provider = provider; self.name = name; self.prices = prices; self.allowance = allowance
        self.allowanceNote = allowanceNote; self.capabilities = capabilities; self.legacyNote = legacyNote; self.caveats = caveats
        self.sources = sources; self.verifiedAt = verifiedAt; self.verification = verification; self.contextNote = contextNote
    }

    public func fact(_ capability: Capability) -> CapabilityFact { capabilities[capability] ?? CapabilityFact(.unverified) }
    /// Monthly billing only, because a trial shouldn't require a year up front. A rupee price beats a converted dollar price.
    public var monthlyPrice: ListPrice? {
        if let checkoutPrice { return checkoutPrice }
        let monthly = prices.filter { $0.cycle == .monthly }
        return monthly.first { $0.money.currency == .inr } ?? monthly.first
    }
    public var isFree: Bool { monthlyPrice?.money.amount == 0 }
    public func isStale(now: Date) -> Bool { now.timeIntervalSince(verifiedAt) > 15 * 86_400 }
}

public struct ModelRate: Codable, Hashable, Sendable {
    /// USD per million tokens.
    public var input: Decimal, output: Decimal, cacheRead: Decimal, cacheWrite5m: Decimal, cacheWrite1h: Decimal
    /// Largest prompt this rate applies to. Nil means no upper limit.
    public var maxPrompt: Int?

    public func cost(_ tokens: TokenCounts) -> Decimal {
        var total = Decimal(tokens.input) * input
        total += Decimal(tokens.output) * output
        total += Decimal(tokens.cacheRead) * cacheRead
        total += Decimal(tokens.cacheWrite5m) * cacheWrite5m
        total += Decimal(tokens.cacheWrite1h) * cacheWrite1h
        return total / 1_000_000
    }
}

public struct PriceTable: Codable, Hashable, Sendable, Identifiable {
    public enum ID: String, Codable, Sendable, CaseIterable, CodingKeyRepresentable { case anthropic, openAI, copilot }
    public var id: ID
    public var rates: [String: [ModelRate]]
    public var source: SourceRef
    public var verifiedAt: Date

    public init(id: ID, rates: [String: [ModelRate]], source: SourceRef, verifiedAt: Date) {
        self.id = id; self.source = source; self.verifiedAt = verifiedAt
        self.rates = rates.mapValues { $0.sorted { ($0.maxPrompt ?? .max) < ($1.maxPrompt ?? .max) } }
    }
    public func rate(_ model: String, prompt: Int) -> ModelRate? {
        guard let tiers = rates[model] else { return nil }
        return tiers.first { prompt <= ($0.maxPrompt ?? .max) } ?? tiers.last
    }
}

public struct PriceRecord: Codable, Hashable, Sendable, Identifiable {
    public enum Method: String, Codable, Sendable { case bundled, live, manual }
    public var planID: String, price: ListPrice, observedAt: Date, source: URL?, method: Method
    public var id: String { "\(planID)|\(price.money.currency.rawValue)|\(price.cycle.rawValue)|\(Int(observedAt.timeIntervalSince1970))" }
}

public struct MarketEvent: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case priceDrop, priceRise, newPlan, planMissing, allowanceChange, newModel, modelPriceChange, news, needsReview
        public var title: String {
            switch self {
            case .priceDrop: "Price drop"
            case .priceRise: "Price rise"
            case .newPlan: "New plan"
            case .planMissing: "Plan no longer listed"
            case .allowanceChange: "Usage limits changed"
            case .newModel: "New model"
            case .modelPriceChange: "Model price changed"
            case .news: "Official update"
            case .needsReview: "Needs your review"
            }
        }
    }
    public var id: String
    public var kind: Kind
    public var provider: ProviderID
    public var title: String
    public var detail: String
    public var url: URL?
    public var date: Date
    public var detectedAt: Date
    public var planID: String?
    public init(id: String, kind: Kind, provider: ProviderID, title: String, detail: String, url: URL?, date: Date, detectedAt: Date, planID: String? = nil) {
        self.id = id; self.kind = kind; self.provider = provider; self.title = title; self.detail = detail
        self.url = url; self.date = date; self.detectedAt = detectedAt; self.planID = planID
    }
}
