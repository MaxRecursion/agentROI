import Foundation

/// A complete, invented account for trying the app and for UI checks. It lives in its own in-memory store and never mixes with real data.
public enum DemoData {
    public struct Bundle: Sendable {
        public var subscriptions: [Subscription], invoices: [Invoice], events: [UsageEvent], readings: [QuotaReading]
        public var coverage: [ProviderID: Coverage], catalog: CatalogState, preferences: Preferences
        public func input(now: Date) -> Dashboard.Input {
            .init(subscriptions: subscriptions, invoices: invoices, events: events, readings: readings, coverage: coverage, catalog: catalog, preferences: preferences, now: now)
        }
    }
    public static let samplePlanID = "demo.sample"

    /// SplitMix64: the same day always produces the same account.
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    public static func make(now: Date, clock: LocalClock = .india) -> Bundle {
        var random = Random(state: 20_270_101)
        let today = clock.dayIndex(now), created = clock.startOfDay(today - 190)
        func due(_ days: Int) -> Date { clock.startOfDay(today + days - 31).addingTimeInterval(36_000) }

        let claude = Subscription(provider: .anthropic, name: "Claude Pro", planID: "claude.pro", price: .inr(2_399), tax: .inclusive, billingAnchor: due(9), fromPool: true, createdAt: created)
        let chatgpt = Subscription(provider: .openAI, name: "ChatGPT Plus", planID: "openai.plus", price: .inr(1_001), tax: .inclusive, billingAnchor: due(17), fromPool: true, createdAt: created)
        let copilot = Subscription(provider: .copilot, name: "Copilot Pro", planID: "copilot.pro", price: .inr(900), tax: .inclusive, billingAnchor: due(12), fromPool: true, createdAt: created)
        let cursor = Subscription(provider: .cursor, name: "Cursor Start", planID: "cursor.start", price: .inr(654), tax: .inclusive, billingAnchor: due(2), createdAt: created)

        var events: [UsageEvent] = []
        let models = [("claude-opus-5.6", 0.5), ("claude-sonnet-5.6", 0.38), ("claude-haiku-5.5", 0.12)].map { (ModelKey.canonical($0.0), $0.1) }
        func pick() -> String { var roll = Double.random(in: 0..<1, using: &random); for (model, share) in models { roll -= share; if roll < 0 { return model } }; return models[0].0 }
        for offset in -129...0 {
            let day = today + offset, weekday = clock.weekday(day), growth = 0.55 + 0.45 * Double(offset + 129) / 129
            let pace = (weekday == 0 ? 0.12 : weekday == 6 ? 0.4 : 1) * growth
            guard Double.random(in: 0..<1, using: &random) < (weekday == 0 || weekday == 6 ? 0.55 : 0.94) else { continue }
            let midnight = clock.startOfDay(day)
            for session in 0..<max(1, Int((Double.random(in: 1.4...4.6, using: &random) * pace).rounded())) {
                let hour = session == 3 ? Double.random(in: 20.5...22, using: &random) : 9.6 + Double(session) * 2.9 + Double.random(in: 0...1.6, using: &random)
                var time = midnight.addingTimeInterval(hour * 3_600), context = Int.random(in: 16_000...24_000, using: &random)
                let model = pick(), id = "demo-\(day)-\(session)"
                for request in 0..<Int.random(in: 8...34, using: &random) {
                    guard time < now else { break }
                    let added = Int.random(in: 400...3_400, using: &random), written = Int.random(in: 150...1_500, using: &random)
                    events.append(UsageEvent(id: "\(id)-\(request)", provider: .anthropic, source: .demo, timestamp: time, model: request % 9 == 4 ? models[2].0 : model, sessionID: id,
                                             tokens: TokenCounts(input: Int.random(in: 3...60, using: &random), output: written, cacheWrite5m: added, cacheRead: context)))
                    context = min(170_000, context + added + written)
                    time = time.addingTimeInterval(Double.random(in: 25...210, using: &random))
                }
            }
            if offset > -75, Double.random(in: 0..<1, using: &random) < 0.8 * pace + 0.1 {
                let tokens = TokenCounts(input: Int.random(in: 20_000...90_000, using: &random), output: Int.random(in: 2_000...11_000, using: &random), cacheRead: Int.random(in: 80_000...500_000, using: &random))
                let model = ModelKey.canonical(offset % 3 == 0 ? "claude-sonnet-5.6" : "gpt-6.1-terra")
                events.append(UsageEvent(id: "demo-gh-\(day)", provider: .copilot, source: .demo, timestamp: midnight, model: model, tokens: tokens, credits: Decimal(Int.random(in: 12...78, using: &random)), billedUSD: 0, isDaily: true))
            }
            if offset > -60, Double.random(in: 0..<1, using: &random) < 0.45 * pace {
                events.append(UsageEvent(id: "demo-cu-\(day)", provider: .cursor, source: .demo, timestamp: midnight.addingTimeInterval(54_000), model: ModelKey.canonical("claude-sonnet-5.6"),
                                         tokens: TokenCounts(input: Int.random(in: 8_000...40_000, using: &random), output: Int.random(in: 1_000...7_000, using: &random), cacheRead: Int.random(in: 30_000...210_000, using: &random))))
            }
        }

        var readings: [QuotaReading] = []
        func simulate(_ provider: ProviderID, _ window: QuotaWindow, nextReset: Date, peaks: ClosedRange<Double>, current: Double, count: Int) {
            for back in 0..<count {
                let reset = nextReset.addingTimeInterval(-Double(back) * window.duration), start = reset.addingTimeInterval(-window.duration)
                let peak = back == 0 ? current : Double.random(in: peaks, using: &random), steps = window == .weekly ? 14 : 4
                for step in 1...steps {
                    let share = Double(step) / Double(steps), end = back == 0 ? now : reset.addingTimeInterval(-60)
                    readings.append(QuotaReading(provider: provider, window: window, usedPercent: (peak * share).rounded(), resetsAt: reset, observedAt: start.addingTimeInterval(end.timeIntervalSince(start) * share)))
                }
            }
        }
        simulate(.anthropic, .weekly, nextReset: now.addingTimeInterval(2 * 86_400 + 5 * 3_600), peaks: 58...84, current: 67, count: 5)
        simulate(.anthropic, .fiveHour, nextReset: now.addingTimeInterval(108 * 60), peaks: 8...91, current: 42, count: 90)
        simulate(.openAI, .weekly, nextReset: now.addingTimeInterval(4 * 86_400), peaks: 2...9, current: 6, count: 5)

        // Each bill falls on its subscription's own renewal day, and never after today.
        var invoices: [Invoice] = []
        for back in 0..<6 {
            for (item, amount) in [(claude, Decimal(2_399)), (chatgpt, 1_001), (copilot, 900), (cursor, 654)] {
                guard let anchor = item.billingAnchor, let date = clock.calendar.date(byAdding: .month, value: -back, to: BillingCalendar.previousRenewal(anchor: anchor, cycle: .monthly, before: now)) else { continue }
                invoices.append(Invoice(id: "demo-\(back)-\(item.name)", provider: item.provider, subscriptionID: item.id, date: date, base: .inr(amount), additional: .inr(back == 2 && item.provider == .cursor ? 430 : back == 4 && item.provider == .copilot ? 265 : 0), note: "", source: .manual))
            }
        }

        var catalog = SeedCatalog.state
        let fictional = ProviderDescriptor(id: "demo-sample", name: "Sample AI (fictional)", product: "Sample Code", accentHex: 0x8E7BFF, symbol: "sparkle", isCustom: true)
        catalog.customProviders = [fictional]
        var abilities = Dictionary(uniqueKeysWithValues: Capability.allCases.map { ($0, CapabilityFact(.yes)) })
        abilities[.claudeCode] = CapabilityFact(.no, "A made-up product for the demo."); abilities[.visualStudio] = CapabilityFact(.no)
        catalog.plans.append(Plan(id: samplePlanID, provider: fictional.id, name: "Sample Plan (fictional)", prices: [ListPrice(.inr(3_499), tax: .inclusive)], allowance: .metered(usd: 42, table: .copilot, overage: true),
                                  allowanceNote: "Made up for the demo: $42 of usage a month", capabilities: abilities, caveats: ["This plan doesn't exist. It shows how a proven switch looks."], sources: [], verifiedAt: now))

        var preferences = Preferences()
        preferences.hasOnboarded = true; preferences.hoursSaved = 18; preferences.hourlyValue = 900
        preferences.claudeEnabled = true; preferences.copilotEnabled = true; preferences.codexEnabled = true; preferences.copilotLogin = "demo"
        preferences.requirements[.claudeCode] = .optional
        preferences.excludedProviders = [.openAI]
        let since = clock.startOfDay(today - 60)
        return Bundle(subscriptions: [claude, chatgpt, copilot, cursor], invoices: invoices.sorted { $0.date > $1.date }, events: events, readings: readings,
                      coverage: [.openAI: Coverage(from: since), .copilot: Coverage(from: since), .cursor: Coverage(from: since)], catalog: catalog, preferences: preferences)
    }
}
