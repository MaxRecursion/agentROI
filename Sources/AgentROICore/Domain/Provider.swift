import Foundation

public struct ProviderID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, Identifiable, CodingKeyRepresentable {
    public let rawValue: String
    public var id: String { rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }

    public static let anthropic: ProviderID = "anthropic"
    public static let openAI: ProviderID = "openai"
    public static let copilot: ProviderID = "copilot"
    public static let cursor: ProviderID = "cursor"
    public static let google: ProviderID = "google"
    public static let kiro: ProviderID = "kiro"
    public static let openCode: ProviderID = "opencode"
    public static let zai: ProviderID = "zai"
    public static let devin: ProviderID = "devin"
    public static let amp: ProviderID = "amp"
    public static let other: ProviderID = "other"
}

/// Everything the UI needs to know about a provider. Adding a provider means adding one of these
/// plus, if its prices can be read automatically, one `PricingSource`.
public struct ProviderDescriptor: Codable, Hashable, Sendable, Identifiable {
    public var id: ProviderID
    public var name: String
    public var product: String
    /// Accent on dark surfaces, and a deeper partner for light ones. The five main pairs were checked for colour-blind separation.
    public var accentHex: UInt32
    public var accentLightHex: UInt32?
    public var symbol: String
    public var pricingURL: URL?
    public var usageURL: URL?
    public var isCustom: Bool

    public init(id: ProviderID, name: String, product: String, accentHex: UInt32, lightHex: UInt32? = nil, symbol: String,
                pricingURL: URL? = nil, usageURL: URL? = nil, isCustom: Bool = false) {
        self.id = id; self.name = name; self.product = product; self.accentHex = accentHex; accentLightHex = lightHex; self.symbol = symbol
        self.pricingURL = pricingURL; self.usageURL = usageURL; self.isCustom = isCustom
    }
}

public enum ProviderRegistry {
    public static let builtIn: [ProviderDescriptor] = [
        .init(id: .anthropic, name: "Claude", product: "Claude and Claude Code", accentHex: 0xE8693A, lightHex: 0xB03C12, symbol: "sparkle",
              pricingURL: URL(string: "https://claude.com/pricing"), usageURL: URL(string: "https://claude.ai/settings/usage")),
        .init(id: .openAI, name: "ChatGPT", product: "ChatGPT and Codex", accentHex: 0x1799B5, lightHex: 0x12A0C6, symbol: "circle.hexagongrid",
              pricingURL: URL(string: "https://chatgpt.com/pricing"), usageURL: URL(string: "https://chatgpt.com/codex/settings/usage")),
        .init(id: .copilot, name: "Copilot", product: "GitHub Copilot", accentHex: 0x9268FA, lightHex: 0x744BA8, symbol: "airplane",
              pricingURL: URL(string: "https://github.com/features/copilot/plans"), usageURL: URL(string: "https://github.com/settings/billing")),
        .init(id: .cursor, name: "Cursor", product: "Cursor (Grok Build)", accentHex: 0x9DBCFD, lightHex: 0x1B45EC, symbol: "cursorarrow.rays",
              pricingURL: URL(string: "https://grok.com/pricing"), usageURL: URL(string: "https://grok.com/dashboard/usage")),
        .init(id: .google, name: "Google AI", product: "Gemini and Antigravity", accentHex: 0xF73E97, lightHex: 0xDC5C92, symbol: "diamond",
              pricingURL: URL(string: "https://gemini.google/in/subscriptions/?hl=en-IN"), usageURL: URL(string: "https://one.google.com")),
        .init(id: .kiro, name: "Kiro", product: "Kiro IDE and CLI", accentHex: 0xA9A2C4, lightHex: 0x6E6690, symbol: "k.circle",
              pricingURL: URL(string: "https://kiro.dev/pricing/")),
        .init(id: .openCode, name: "OpenCode", product: "OpenCode Go", accentHex: 0x9AA6B8, lightHex: 0x5C6778, symbol: "chevron.left.forwardslash.chevron.right",
              pricingURL: URL(string: "https://opencode.ai/go")),
        .init(id: .zai, name: "Z.ai", product: "GLM Coding Plan", accentHex: 0x86A9B8, lightHex: 0x47727F, symbol: "z.circle",
              pricingURL: URL(string: "https://z.ai/subscribe")),
        .init(id: .devin, name: "Devin", product: "Devin (formerly Windsurf)", accentHex: 0x8FA3C7, lightHex: 0x566C96, symbol: "wind",
              pricingURL: URL(string: "https://devin.ai/pricing")),
        .init(id: .amp, name: "Amp", product: "Amp", accentHex: 0xC08A8A, lightHex: 0x8F5757, symbol: "bolt",
              pricingURL: URL(string: "https://ampcode.com/pricing")),
        .init(id: .other, name: "Other AI", product: "Not assigned yet", accentHex: 0x8D97A8, lightHex: 0x667080, symbol: "square.stack.3d.up"),
    ]

    public static func descriptor(_ id: ProviderID, custom: [ProviderDescriptor] = []) -> ProviderDescriptor {
        custom.first { $0.id == id } ?? builtIn.first { $0.id == id }
            ?? ProviderDescriptor(id: id, name: id.rawValue.capitalized, product: id.rawValue.capitalized,
                                  accentHex: 0x8D97A8, lightHex: 0x667080, symbol: "app.dashed", isCustom: true)
    }
}
