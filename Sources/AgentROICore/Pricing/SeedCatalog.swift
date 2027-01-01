import Foundation

/// Snapshot of official pages read on 1 January 2027. It exists so the app is useful offline on first launch;
/// every live check replaces or re-confirms it, and anything older than two weeks is shown as out of date.
public enum SeedCatalog {
    public static let verifiedAt = Timestamp.parse("2027-01-01T00:00:00Z")!
    public static let rate = ExchangeRate(inrPerUSD: Decimal(string: "93.53")!, date: Timestamp.parse("2026-12-31")!, source: FXClient.source)

    private static let docs = "https://docs.github.com/en/copilot/"
    private static let grok = "https://docs.grok.com/"
    private static func url(_ text: String) -> URL { URL(string: text)! }

    // MARK: Where live prices come from

    public static let sources: [PricingSource] = [
        .init(id: "claude-plans", provider: .anthropic, title: "Claude pricing", url: url("https://claude.com/pricing"), reader: .anchored([
            .init("claude.pro", "Claude Pro", heading: "Pro"), .init("claude.max", "Claude Max", heading: "Max"), .init("claude.ultra", "Claude Ultra", heading: "Ultra")])),
        .init(id: "claude-models", provider: .anthropic, title: "Claude API pricing", url: url("https://platform.claude.com/docs/en/about-claude/pricing.md"), reader: .anthropicModels),
        .init(id: "openai-plans", provider: .openAI, title: "ChatGPT and Codex pricing", url: url("https://learn.chatgpt.com/docs/pricing.md"), reader: .openAIPlans),
        .init(id: "openai-models", provider: .openAI, title: "OpenAI API pricing", url: url("https://developers.openai.com/api/docs/pricing.md"), reader: .openAIModels),
        .init(id: "copilot-plans", provider: .copilot, title: "Copilot billing for individuals", url: url("https://docs.github.com/api/article/body?pathname=/en/copilot/concepts/billing-and-usage/individuals/billing"), reader: .copilotPlans),
        .init(id: "copilot-models", provider: .copilot, title: "Copilot models and pricing", url: url("https://docs.github.com/api/article/body?pathname=/en/copilot/reference/copilot-billing/models-and-pricing"), reader: .copilotModels),
        .init(id: "grok-plans", provider: .cursor, title: "X Subscription pricing", url: url(grok + "x-subscription/pricing.md"), reader: .grokPlans),
        .init(id: "cursor-legacy", provider: .cursor, title: "Legacy Cursor plans", url: url(grok + "build/agents-window/account/pricing/legacy-cursor-plans.md"), reader: .cursorLegacyPlans),
        .init(id: "google-plans", provider: .google, title: "Google AI plans, India", url: url("https://gemini.google/in/subscriptions/?hl=en-IN"), reader: .anchored([
            .init("google.plus", "Google AI Plus", heading: "Google AI Plus"), .init("google.pro", "Google AI Pro", heading: "Google AI Pro"),
            .init("google.ultra-5x", "Google AI Ultra 5x", phrase: ": 5x higher usage limits"), .init("google.ultra-20x", "Google AI Ultra 20x", phrase: ": 20x higher usage limits")])),
        .init(id: "kiro-plans", provider: .kiro, title: "Kiro pricing", url: url("https://kiro.dev/pricing/"), reader: .anchored([
            .init("kiro.free", "Kiro Free", heading: "KIRO FREE"), .init("kiro.pro", "Kiro Pro", heading: "KIRO PRO"), .init("kiro.pro-plus", "Kiro Pro+", heading: "KIRO PRO+"),
            .init("kiro.pro-max", "Kiro Pro Max", heading: "KIRO PRO MAX"), .init("kiro.power", "Kiro Power", heading: "KIRO POWER")])),
        .init(id: "opencode-plans", provider: .openCode, title: "OpenCode Go", url: url("https://opencode.ai/go"), reader: .anchored([
            .init("opencode.go", "OpenCode Go", heading: "Go"), .init("opencode.go-plus", "OpenCode Go Plus", heading: "Go Plus")])),
        .init(id: "devin-plans", provider: .devin, title: "Devin pricing", url: url("https://devin.ai/pricing"), reader: .anchored([
            .init("devin.pro", "Devin Pro", heading: "Pro"), .init("devin.max", "Devin Max", heading: "Max")])),
        .init(id: "amp-watch", provider: .amp, title: "Amp pricing", url: url("https://ampcode.com/pricing"), reader: .watch),
        .init(id: "claude-news", provider: .anthropic, title: "Claude Platform release notes", url: url("https://platform.claude.com/docs/en/release-notes/overview.md"), reader: .feed(keywords: ["launched **", "launched claude", "pricing", "claude code", "rate limit", "costs $"])),
        .init(id: "openai-news", provider: .openAI, title: "OpenAI news", url: url("https://openai.com/news/rss.xml"), reader: .feed(keywords: ["codex", "chatgpt plus", "chatgpt pro", "chatgpt go", "gpt-"])),
        .init(id: "copilot-news", provider: .copilot, title: "GitHub changelog", url: url("https://github.blog/changelog/label/copilot/feed/"), reader: .feed(keywords: ["copilot"])),
        .init(id: "cursor-news", provider: .cursor, title: "Cursor changelog", url: url("https://cursor.com/changelog/rss.xml"), reader: .feed(keywords: [])),
        .init(id: "kiro-news", provider: .kiro, title: "Kiro changelog", url: url("https://kiro.dev/changelog/feed.rss"), reader: .feed(keywords: [])),
    ]

    public static var state: CatalogState {
        func table(_ id: PriceTable.ID, _ text: String, _ title: String, _ link: String) -> PriceTable {
            PriceTable(id: id, rates: SeedPrices.parse(text), source: SourceRef(title, link), verifiedAt: verifiedAt)
        }
        return CatalogState(plans: plans, tables: [
            table(.anthropic, SeedPrices.anthropic, "Claude API pricing", "https://platform.claude.com/docs/en/about-claude/pricing"),
            table(.openAI, SeedPrices.openAI, "OpenAI API pricing", "https://developers.openai.com/api/docs/pricing"),
            table(.copilot, SeedPrices.copilot, "Copilot models and pricing", docs + "reference/copilot-billing/models-and-pricing"),
        ])
    }

    // MARK: Capability profiles, one per product rather than per plan

    private static func facts(yes: [Capability], limited: [Capability: String] = [:], no: [Capability: String] = [:]) -> [Capability: CapabilityFact] {
        var out = Dictionary(uniqueKeysWithValues: yes.map { ($0, CapabilityFact(.yes)) })
        for (capability, note) in limited { out[capability] = CapabilityFact(.limited, note) }
        for (capability, note) in no { out[capability] = CapabilityFact(.no, note) }
        return out   // Anything not mentioned stays "unverified".
    }
    private static let notClaudeCode = "Claude models may be offered, but not the Claude Code product."
    private static let claudeCode = facts(yes: [.claudeCode, .terminalAgent, .repoEditing, .vsCode, .jetBrains, .mcp, .parallelAgents, .cloudAgents, .headless, .claudeModels],
                                          no: [.codeCompletion: "Claude Code's docs don't list inline completion.", .openAIModels: "Claude models only.", .geminiModels: "Claude models only."])
    private static let codex = facts(yes: [.terminalAgent, .repoEditing, .vsCode, .mcp, .parallelAgents, .cloudAgents, .headless, .openAIModels],
                                     limited: [.jetBrains: "Through JetBrains' own Codex integration."],
                                     no: [.claudeCode: notClaudeCode, .claudeModels: "OpenAI models only.", .geminiModels: "OpenAI models only.", .codeCompletion: "Codex's docs don't list inline completion."])
    private static let copilot = facts(yes: [.terminalAgent, .repoEditing, .vsCode, .jetBrains, .visualStudio, .codeCompletion, .mcp, .cloudAgents, .headless, .claudeModels, .openAIModels, .geminiModels],
                                       limited: [.parallelAgents: "Several cloud agent sessions can run at once."], no: [.claudeCode: notClaudeCode])
    private static let grokBuild = facts(yes: [.terminalAgent, .repoEditing, .mcp, .parallelAgents, .cloudAgents, .headless],
                                         limited: [.vsCode: "Its own editor, based on VS Code.", .claudeModels: "Billed separately at API prices from the first request.",
                                                   .openAIModels: "Billed separately at API prices.", .geminiModels: "Billed separately at API prices."], no: [.claudeCode: notClaudeCode])
    private static let cursorPro = facts(yes: [.terminalAgent, .repoEditing, .codeCompletion, .mcp, .parallelAgents, .cloudAgents, .headless, .claudeModels, .openAIModels, .geminiModels],
                                         limited: [.vsCode: "Its own editor, based on VS Code."], no: [.claudeCode: notClaudeCode])
    private static let gemini = facts(yes: [.terminalAgent, .repoEditing, .mcp, .headless, .geminiModels],
                                      limited: [.claudeModels: "Antigravity offers some third-party models. Check which ones in the app."], no: [.claudeCode: notClaudeCode])
    private static let kiro = facts(yes: [.terminalAgent, .repoEditing, .mcp, .headless, .claudeModels],
                                    limited: [.vsCode: "Its own editor; others connect through ACP.", .jetBrains: "Through ACP-compatible IDEs."], no: [.claudeCode: notClaudeCode])
    private static let openModels = facts(yes: [.terminalAgent, .repoEditing],
                                          limited: [.claudeCode: "The Claude Code app connects to it, but runs open-weight models instead of Claude."],
                                          no: [.claudeModels: "Open-weight models only.", .openAIModels: "Open-weight models only."])
    private static let devin = facts(yes: [.repoEditing, .codeCompletion, .cloudAgents, .claudeModels, .openAIModels, .geminiModels],
                                     limited: [.vsCode: "Its own editor, formerly Windsurf."], no: [.claudeCode: notClaudeCode])
    private static func with(_ base: [Capability: CapabilityFact], _ changes: [Capability: CapabilityFact]) -> [Capability: CapabilityFact] { base.merging(changes) { $1 } }

    private static func usd(_ amount: Decimal, _ cycle: BillingCycle = .monthly, _ tax: TaxTreatment = .unspecified) -> ListPrice { ListPrice(.usd(amount), cycle, tax: tax) }

    // MARK: Plans

    public static let plans: [Plan] = {
        var all: [Plan] = []
        func add(_ id: String, _ provider: ProviderID, _ name: String, _ prices: [ListPrice], _ allowance: Allowance, _ note: String, _ capabilities: [Capability: CapabilityFact],
                 _ sources: [SourceRef], legacy: String? = nil, caveats: [String] = [], context: String? = nil) {
            all.append(Plan(id: id, provider: provider, name: name, prices: prices, allowance: allowance, allowanceNote: note, capabilities: capabilities,
                            legacyNote: legacy, caveats: caveats, sources: sources, verifiedAt: verifiedAt, contextNote: context))
        }

        let claude = [SourceRef("Claude pricing", "https://claude.com/pricing"), SourceRef("Claude Code overview", "https://code.claude.com/docs/en/overview")]
        let rupees = "Press reports say Claude bills in rupees in India since July 2026, but the official page we can read lists dollars. Enter your checkout price to use it."
        add("claude.pro", .anthropic, "Claude Pro", [usd(20, .monthly, .exclusive), usd(200, .annual, .exclusive)], .relative(family: "claude", weekly: 1, fiveHour: 1),
            "A rolling 5-hour limit and a weekly limit, shared with Claude chat. Anthropic doesn't publish token figures.", claudeCode, claude, caveats: [rupees, "Fable models need paid usage credits on this plan."])
        add("claude.max", .anthropic, "Claude Max", [usd(100, .monthly, .exclusive)], .relative(family: "claude", weekly: 5, fiveHour: 5),
            "5× Pro usage every 5 hours and every week", claudeCode, claude, caveats: [rupees, "Fable is included up to half the weekly limit.", "Includes $100 a month of API credits, which don't add to Claude Code limits."])
        add("claude.ultra", .anthropic, "Claude Ultra", [usd(200, .monthly, .exclusive)], .relative(family: "claude", weekly: 10, fiveHour: nil),
            "10× Pro usage every week, with no 5-hour limit for verified accounts", claudeCode, claude, caveats: [rupees, "The 5-hour limit is lifted only for verified accounts."])
        add("claude.free", .anthropic, "Claude Free", [usd(0)], .stated, "Limited chat usage", facts(yes: [.claudeModels], no: [.claudeCode: "Claude Code needs a paid plan.", .terminalAgent: "Claude Code needs a paid plan.", .repoEditing: "Claude Code needs a paid plan."]), claude)

        let chatgpt = [SourceRef("ChatGPT and Codex pricing", "https://learn.chatgpt.com/docs/pricing"), SourceRef("ChatGPT plans", "https://chatgpt.com/pricing")]
        let inr = "OpenAI supports rupee billing in India, with UPI on Go and Plus. The rupee price only appears at checkout."
        add("openai.go", .openAI, "ChatGPT Go", [usd(8)], .stated, "Codex in the desktop app only, with GPT-6 Luna",
            facts(yes: [.openAIModels], no: [.terminalAgent: "The Codex CLI starts at Plus.", .repoEditing: "Full Codex starts at Plus.", .mcp: "Full Codex starts at Plus.", .claudeCode: notClaudeCode, .claudeModels: "OpenAI models only."]), chatgpt, caveats: [inr])
        add("openai.plus", .openAI, "ChatGPT Plus", [usd(20)], .stated, "About 17–180 GPT-6.2 Sol messages per 5 hours, plus weekly limits. Message counts can't be converted to tokens.", codex, chatgpt,
            caveats: [inr, "ChatGPT, Codex and cloud tasks share one allowance."])
        for tier in [100, 200, 500] {
            add("openai.pro-\(tier)", .openAI, "ChatGPT Pro \(tier)", [usd(Decimal(tier))], .stated, "More weekly usage than Plus and currently no 5-hour limit. The multiple isn't published.", codex, chatgpt, caveats: ["ChatGPT, Codex and cloud tasks share one allowance."])
        }

        let github = [SourceRef("Copilot billing for individuals", docs + "concepts/billing-and-usage/individuals/billing"), SourceRef("Copilot feature matrix", docs + "reference/copilot-feature-matrix"),
                      SourceRef("Copilot models and pricing", docs + "reference/copilot-billing/models-and-pricing")]
        let flex = "Part of the allowance is a flex amount GitHub can change."
        for (slug, name, price, credits) in [("pro", "Copilot Pro", 10, 1_500), ("pro-plus", "Copilot Pro+", 39, 7_000), ("max", "Copilot Max", 100, 20_000)] {
            add("copilot." + slug, .copilot, name, [usd(Decimal(price))], .metered(usd: Decimal(credits) / 100, table: .copilot, overage: true),
                "\(INRFormat.string(Decimal(credits), symbol: false)) AI credits a month, worth $\(credits / 100) at published token prices", copilot, github,
                caveats: [flex, "Credits reset on the 1st at 00:00 UTC (5:30 am IST) and don't roll over.", "Inline completions don't use credits."])
        }
        add("copilot.free", .copilot, "Copilot Free", [usd(0)], .stated, "2,000 completions a month and a small credit allowance",
            with(copilot, [.codeCompletion: .init(.limited, "2,000 completions a month."), .terminalAgent: .init(.limited, "Small credit allowance."), .repoEditing: .init(.limited, "Small credit allowance."),
                           .claudeModels: .init(.limited, "Auto model selection only."), .cloudAgents: .init(.unverified)]), github)

        let x = [SourceRef("X Subscription pricing", grok + "x-subscription/pricing"), SourceRef("Grok Build models and pricing", grok + "build/agents-window/models-and-pricing")]
        let plusLimits: [Capability: CapabilityFact] = [.cloudAgents: .init(.no, "Starts at Premium."), .claudeModels: .init(.no, "Starts at Premium."), .openAIModels: .init(.no, "Starts at Premium."), .geminiModels: .init(.no, "Starts at Premium."), .headless: .init(.unverified)]
        for (slug, name, price, annual, multiple) in [("plus", "Grok Plus", 8, 80, 1), ("premium", "Grok Premium", 30, 300, 4), ("super", "Grok Super", 100, 1_000, 15), ("ultra", "Grok Ultra", 200, 2_000, 50)] {
            add("grok." + slug, .cursor, name, [usd(Decimal(price), .monthly, .exclusive), usd(Decimal(annual), .annual, .exclusive)], .relative(family: "grok", weekly: Decimal(multiple), fiveHour: nil),
                multiple == 1 ? "A weekly pool for Grok and Composer models" : "\(multiple)× the weekly pool of Plus, for Grok and Composer models", slug == "plus" ? with(grokBuild, plusLimits) : grokBuild, x,
                caveats: ["The pool covers Grok and Composer models only.", "This is what new Cursor customers buy today."], context: slug == "plus" ? "Grok 4.7 runs with a 256K context window." : nil)
        }
        add("grok.free", .cursor, "Grok Free", [usd(0), usd(0, .annual)], .stated, "Listed only as limited usage", [.claudeCode: .init(.no, notClaudeCode)], x)
        let old = [SourceRef("Legacy Cursor plans", grok + "build/agents-window/account/pricing/legacy-cursor-plans")]
        add("cursor.start", .cursor, "Cursor Start", [ListPrice(.inr(649), tax: .inclusive)], .stated, "A monthly pool for Grok and Composer models. Its size isn't published.",
            facts(yes: [.repoEditing, .mcp, .cloudAgents], limited: [.vsCode: "Its own editor, based on VS Code."],
                  no: [.claudeCode: notClaudeCode, .claudeModels: "Grok and Composer models only.", .openAIModels: "Grok and Composer models only.", .geminiModels: "Grok and Composer models only.", .headless: "The SDK and Automations aren't included."]),
            old + [SourceRef("Grok Build Start", grok + "build/agents-window/help/account-and-billing/cursor-start")], legacy: "Closed to new customers. It can only be bought from a free account, so you can't switch back to it from another paid plan.")
        for (slug, name, price) in [("pro", "Cursor Pro", 20), ("pro-plus", "Cursor Pro+", 60), ("ultra", "Cursor Ultra", 200)] {
            add("cursor." + slug, .cursor, name, [usd(Decimal(price))], .stated, "Two monthly pools, one for Grok and Composer models and one for other models at API prices. Sizes aren't published.", cursorPro, old, legacy: "Closed to new customers. Existing subscriptions keep working.")
        }

        let google = [SourceRef("Google AI plans, India", "https://gemini.google/in/subscriptions/?hl=en-IN"), SourceRef("Gemini CLI quotas", "https://geminicli.com/docs/resources/quota-and-pricing/")]
        add("google.plus", .google, "Google AI Plus", [ListPrice(.inr(399)), usd(Decimal(string: "4.99")!)], .stated, "2× the free Gemini limits. Antigravity isn't included.", facts(yes: [.geminiModels], no: [.claudeCode: notClaudeCode, .terminalAgent: "Coding tools start at Google AI Pro.", .repoEditing: "Coding tools start at Google AI Pro.", .mcp: "Coding tools start at Google AI Pro."]), google)
        add("google.pro", .google, "Google AI Pro", [ListPrice(.inr(1_950)), usd(Decimal(string: "19.99")!)], .stated, "Entry limits in Antigravity and 1,500 Gemini CLI requests a day. Requests can't be converted to tokens.", gemini, google)
        add("google.ultra-5x", .google, "Google AI Ultra 5x", [ListPrice(.inr(6_500)), usd(Decimal(string: "99.99")!)], .relative(family: "google", weekly: 5, fiveHour: nil), "5× the limits of Google AI Pro", gemini, google)
        add("google.ultra-20x", .google, "Google AI Ultra 20x", [ListPrice(.inr(19_500)), usd(Decimal(string: "199.99")!)], .relative(family: "google", weekly: 20, fiveHour: nil), "20× the limits of Google AI Pro", gemini, google)

        let kiroDocs = [SourceRef("Kiro pricing", "https://kiro.dev/pricing/"), SourceRef("Kiro billing", "https://kiro.dev/docs/billing/")]
        for (slug, name, price, credits) in [("pro", "Kiro Pro", 20, "1,000"), ("pro-plus", "Kiro Pro+", 40, "2,000"), ("pro-max", "Kiro Pro Max", 100, "5,000"), ("power", "Kiro Power", 200, "10,000")] {
            add("kiro." + slug, .kiro, name, [usd(Decimal(price))], .stated, "\(credits) credits a month, then $0.04 each. A credit is a unit of work with no published token value.", kiro, kiroDocs, caveats: ["A first upgrade to Pro is free for the rest of that month, which makes a trial cheap."])
        }

        add("kiro.free", .kiro, "Kiro Free", [usd(0)], .stated, "50 credits a month, with open-weight models, Claude Sonnet 4.5 and Claude Haiku 4.5",
            with(kiro, [.terminalAgent: .init(.limited, "50 credits a month."), .repoEditing: .init(.limited, "50 credits a month."), .mcp: .init(.limited, "50 credits a month."), .headless: .init(.unverified), .claudeModels: .init(.limited, "Sonnet 4.5 and Haiku 4.5 only.")]), kiroDocs)

        let go = [SourceRef("OpenCode Go", "https://opencode.ai/go")]
        add("opencode.go", .openCode, "OpenCode Go", [usd(10, .monthly, .exclusive)], .stated, "Per-model limits, typically $15–$20 of usage a month, on open-weight models", openModels, go)
        add("opencode.go-plus", .openCode, "OpenCode Go Plus", [usd(40, .monthly, .exclusive)], .stated, "Four times the limits of Go, on open-weight models", openModels, go)
        add("zai.lite", .zai, "GLM Coding Lite", [], .stated, "2,000 credits per 5 hours and 10,000 a week, on GLM models", openModels, [SourceRef("GLM Coding Plan", "https://docs.z.ai/devpack/overview"), SourceRef("Z.ai plans", "https://z.ai/subscribe")],
            caveats: ["The price page needs a browser, so the price is unknown here. Open it and enter what you see."])
        let devinDocs = [SourceRef("Devin pricing", "https://devin.ai/pricing")]
        add("devin.free", .devin, "Devin Free", [usd(0)], .stated, "Light agent quota with unlimited Tab completions", with(devin, [.cloudAgents: .init(.no, "Starts at Pro."), .repoEditing: .init(.limited, "Light quota.")]), devinDocs)
        add("devin.pro", .devin, "Devin Pro", [usd(20)], .stated, "Larger quotas that include frontier models. Amounts aren't published.", devin, devinDocs, caveats: ["Extra usage is sold at API prices."])
        add("devin.max", .devin, "Devin Max", [usd(200)], .stated, "Significantly higher quotas than Pro. Amounts aren't published.", devin, devinDocs)
        return all
    }()
}
