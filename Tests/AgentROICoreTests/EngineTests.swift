#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import AgentROICore

private typealias F = Fixture

@Suite("Recommendations") struct EngineTests {
    @Test func meteredCoverageFollowsTheArithmetic() {
        // 30 days × 1M tokens × $1 = $30 of a $40 allowance.
        let engine = F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("p")], events: F.events(.anthropic, days: 30))
        let now = engine.evaluate(F.plan("p"))
        #expect(abs((now.utilisation ?? 0) - 0.75) < 0.0001); #expect(now.verdict == .covers); #expect(now.extraMonthly == 0)
        #expect(now.savings?.monthly == 1_455); #expect(now.savings?.annual == 17_460)
        // Double the work: $20 over the allowance at ₹90, plus the 3.5% foreign fee. This plan's prices include tax.
        let doubled = engine.evaluate(F.plan("p"), scale: 2)
        #expect(doubled.verdict == .coversWithExtra); #expect(doubled.risk == .exceeded)
        #expect(doubled.extraMonthly == 1_863); #expect(doubled.proposedMonthly == 5_362)
    }

    @Test func sharedAllowanceAddsProvidersTogether() {
        // Each fits alone; together they don't.
        let events = F.events(.anthropic, days: 30) + F.events(.cursor, days: 30)
        let result = F.evaluator([F.subscription(.anthropic, 4_300), F.subscription(.cursor, 654)], [], events: events).evaluate(F.plan("p", .init(rawValue: "acme"), price: 3_499, .metered(usd: 40, table: .copilot, overage: false)))
        #expect(abs((result.utilisation ?? 0) - 1.5) < 0.0001); #expect(result.verdict == .falls); #expect(result.extraMonthly == nil)
    }

    @Test func incomparableUnitsNeedATrial() {
        let plan = F.plan("p", price: 2_000, .stated), engine = F.evaluator([F.subscription(.anthropic, 4_954)], [plan], events: F.events(.anthropic, days: 30))
        let result = engine.evaluate(plan)
        #expect(result.verdict == .trialNeeded); #expect(result.utilisation == nil); #expect(result.coverage == nil); #expect(result.extraMonthly == nil); #expect(result.risk == .unknown)
        #expect(engine.report().headline.answer == .unproven)
        #expect(engine.trial(for: result).count >= 4)
        #expect(engine.report().recommendations.allSatisfy { $0.planID != "p" || !$0.isDefinitive })
    }

    @Test func missingProviderDataBlocksADefiniteSwitch() {
        // Cursor is paid for but nothing is known about its use.
        let plan = F.plan("p"), engine = F.evaluator([F.subscription(.anthropic, 4_300), F.subscription(.cursor, 654)], [plan], events: F.events(.anthropic, days: 30))
        let result = engine.evaluate(plan), report = engine.report()
        #expect(result.isPartial); #expect(result.verdict == .trialNeeded); #expect(result.coverage == nil); #expect(result.unmeasured == [.cursor])
        #expect(report.headline.answer != .yes); #expect(report.first(.insufficient) != nil)
        #expect(report.recommendations.filter { [.bestSingle, .cheapest].contains($0.kind) }.allSatisfy { !$0.isDefinitive })
    }

    @Test func aProvenMinimumCanStillRuleAPlanOut() {
        let plan = F.plan("p", .init(rawValue: "acme"), price: 900, .metered(usd: 10, table: .copilot, overage: false))
        let result = F.evaluator([F.subscription(.anthropic, 4_300), F.subscription(.cursor, 654)], [plan], events: F.events(.anthropic, days: 30)).evaluate(plan)
        #expect(result.isPartial); #expect(result.verdict == .falls)
    }

    @Test func leavingAProviderOutMakesTheRestProvable() {
        let engine = F.evaluator([F.subscription(.anthropic, 4_300), F.subscription(.openAI, 654)], [F.plan("p")], events: F.events(.anthropic, days: 30), excluded: [.openAI])
        #expect(engine.report().headline.answer == .yes)
        #expect(engine.currentMonthly == 4_954)   // It is still being paid for.
    }

    @Test func unpricedModelsAreUnknownNotFree() {
        let engine = F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("p")], events: F.events(.anthropic, days: 30, model: "brand-new"))
        #expect(engine.evaluate(F.plan("p")).verdict == .trialNeeded)
    }

    @Test func aFewDaysAreNeverStretchedToAMonth() {
        let engine = F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("p")], events: F.events(.anthropic, days: 4))
        #expect(engine.evaluate(F.plan("p")).utilisation == nil); #expect(engine.report().headline.answer != .yes)
    }

    @Test func tenDaysGiveALowConfidenceAnswerOnly() {
        let report = F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("p")], events: F.events(.anthropic, days: 10)).report()
        #expect(report.headline.answer == .likely); #expect(report.evaluation("p")?.confidence == .low); #expect(report.first(.bestSingle)?.isDefinitive == false)
    }

    @Test func noUsageGivesNoAnswer() {
        #expect(F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("p")], events: []).report().headline.answer == .noData)
    }

    @Test func claudeModelsAreNotClaudeCode() {
        let plan = F.plan("p", .copilot, facts: [.claudeModels: .init(.yes), .claudeCode: .init(.no)]), engine = F.evaluator([F.subscription(.anthropic, 4_954, plan: "mine")],
            [plan, F.plan("mine", .anthropic, .relative(family: "claude", weekly: 1, fiveHour: 1))], events: F.events(.anthropic, days: 30), requirements: [.claudeCode: .mandatory])
        let result = engine.evaluate(plan)
        #expect(result.verdict == .missingFeature); #expect(result.missingMandatory == [.claudeCode]); #expect(result.lost.contains(.claudeCode))
        #expect(result.notes.contains { $0.contains("not Claude Code") })
    }

    @Test func planMultiplesApplyOnlyWithinAFamily() {
        let pro = F.plan("pro", .anthropic, price: 2_000, .relative(family: "claude", weekly: 1, fiveHour: 1)), max = F.plan("max", .anthropic, price: 9_000, .relative(family: "claude", weekly: 5, fiveHour: 5))
        let grok = F.plan("grok", .cursor, price: 2_000, .relative(family: "grok", weekly: 4, fiveHour: nil))
        let readings = [QuotaReading(provider: .anthropic, window: .weekly, usedPercent: 80, resetsAt: F.now.addingTimeInterval(86_400), observedAt: F.now.addingTimeInterval(-3_600)),
                        QuotaReading(provider: .anthropic, window: .fiveHour, usedPercent: 60, resetsAt: F.now.addingTimeInterval(3_600), observedAt: F.now.addingTimeInterval(-3_600))]
        let engine = F.evaluator([F.subscription(.anthropic, 2_000, plan: "pro")], [pro, max, grok], events: F.events(.anthropic, days: 30), readings: readings)
        #expect(abs((engine.evaluate(max).utilisation ?? 0) - 0.16) < 0.0001)
        #expect(abs((engine.evaluate(pro).utilisation ?? 0) - 0.8) < 0.0001)
        #expect(engine.evaluate(grok).utilisation == nil)
        // At double the work Pro can't hold it, and there is no published overage to lean on.
        #expect(engine.evaluate(pro, scale: 2).verdict == .falls)
    }

    @Test func missingShortWindowKeepsTheAnswerOpen() {
        let pro = F.plan("pro", .anthropic, .relative(family: "claude", weekly: 1, fiveHour: 1))
        let weekly = [QuotaReading(provider: .anthropic, window: .weekly, usedPercent: 10, resetsAt: F.now.addingTimeInterval(86_400), observedAt: F.now)]
        #expect(F.evaluator([F.subscription(.anthropic, 2_000, plan: "pro")], [pro], events: F.events(.anthropic, days: 30), readings: weekly).evaluate(pro).utilisation == nil)
    }

    @Test func overBudgetPlansAnswerNo() {
        let report = F.evaluator([F.subscription(.anthropic, 4_954)], [F.plan("dear", price: 11_000)], events: F.events(.anthropic, days: 30)).report()
        #expect(report.headline.answer == .no); #expect(report.first(.bestSingle) == nil); #expect(report.first(.cheapest)?.planID == "dear")
    }

    @Test func freeTiersAndClosedPlansAreNeverTheAnswer() {
        let plans = [F.plan("free", price: 0), F.plan("closed", price: 500, .metered(usd: 90, table: .copilot, overage: true), legacy: "Closed to new customers."), F.plan("p")]
        #expect(F.evaluator([F.subscription(.anthropic, 4_954)], plans, events: F.events(.anthropic, days: 30)).report().headline.planID == "p")
    }

    @Test func employerPlansKeepProvidingTheirFeatures() {
        let work = F.plan("work", .copilot, facts: [.codeCompletion: .init(.yes)]), mine = F.plan("mine", .anthropic, facts: [.codeCompletion: .init(.yes), .mcp: .init(.yes)]), target = F.plan("p", "acme", facts: [.mcp: .init(.yes)])
        let engine = F.evaluator([F.subscription(.anthropic, 2_000, plan: "mine"), F.subscription(.copilot, 3_000, plan: "work", sponsor: .employer)], [work, mine, target], events: F.events(.anthropic, days: 30))
        #expect(engine.evaluate(target).lost.isEmpty); #expect(engine.currentMonthly == 2_000)
    }

    @Test func nothingIsAGainWhileCurrentPlansAreUnknown() {
        let target = F.plan("p", "acme", facts: [.mcp: .init(.yes)]), mine = F.plan("mine", .anthropic, facts: [.claudeCode: .init(.yes)])
        let unknown = F.evaluator([F.subscription(.anthropic, 4_954)], [target, mine], events: F.events(.anthropic, days: 30)).evaluate(target)
        #expect(!unknown.knowsCurrentPlans); #expect(unknown.gained.isEmpty)
        let known = F.evaluator([F.subscription(.anthropic, 4_954, plan: "mine")], [target, mine], events: F.events(.anthropic, days: 30)).evaluate(target)
        #expect(known.knowsCurrentPlans); #expect(known.gained == [.mcp])
    }

    @Test func employerPaidWorkIsNotYoursToMove() {
        let engine = F.evaluator([F.subscription(.anthropic, 2_000), F.subscription(.copilot, 3_000, sponsor: .employer)], [F.plan("p")], events: F.events(.anthropic, days: 30) + F.events(.copilot, days: 30))
        #expect(engine.required == [.anthropic])
    }

    @Test func idleSubscriptionsAreFlagged() {
        let engine = F.evaluator([F.subscription(.anthropic, 3_000), F.subscription(.cursor, 654)], [F.plan("p")], events: F.events(.anthropic, days: 30) + F.events(.cursor, days: 30, skippingLast: 28), coverage: [.cursor: Coverage(from: F.now.addingTimeInterval(-29 * 86_400))])
        let report = engine.report()
        #expect(report.insights.first { $0.provider == .cursor }?.isUnderused == true); #expect(report.insights.first { $0.provider == .anthropic }?.isUnderused == false)
        // Idle days aren't unused allowance, so they never turn into rupees.
        #expect(report.insights.first { $0.provider == .cursor }?.measure == .days); #expect(report.insights.first { $0.provider == .cursor }?.unusedValue == nil)
        #expect(report.first(.underused)?.title == "cursor")
    }

    @Test func daysAfterTheLastImportAreUnknownNotIdle() {
        // A file exported ten days ago says nothing about the days since.
        let profile = WorkloadProfile.build(events: F.events(.cursor, days: 30, skippingLast: 10), coverage: [.cursor: Coverage(through: F.now.addingTimeInterval(-10 * 86_400))], now: F.now)
        #expect(profile.workload(.cursor)?.observedDays == 20); #expect(profile.workload(.cursor)?.activeDays == 20)
    }

    @Test func unallocatedPoolIsReportedAsAGap() throws {
        let items = try PoolAllocator.allocate(pool: 4_300, to: [F.subscription(.anthropic, 2_000)]) + [F.subscription(.cursor, 654)]
        let report = F.evaluator(items, [F.plan("p")], events: F.events(.anthropic, days: 30) + F.events(.cursor, days: 30)).report()
        #expect(report.gaps.contains { $0.fix == .allocate }); #expect(report.headline.answer == .yes ? false : true)
    }

    @Test func replayFindsTheDayCreditsRunOut() {
        let engine = F.evaluator([F.subscription(.anthropic, 4_954)], [], events: F.events(.anthropic, days: 30))
        let replay = engine.replay(F.plan("p", "acme", price: 1_000, .metered(usd: 20, table: .copilot, overage: false)))
        #expect(replay.days.count == 30); #expect(replay.isCumulative)
        #expect(replay.runsOut == LocalClock.india.startOfDay(engine.profile.today - 9))   // Day 21 of 30.
        #expect(engine.replay(F.plan("p", "acme", .stated)).days.allSatisfy { $0.level == nil })
    }

    @Test func burstsAndConcurrencyAreMeasured() {
        let start = F.now.addingTimeInterval(-7_200)
        let events = (0..<40).map { UsageEvent(id: "e\($0)", provider: .anthropic, source: .demo, timestamp: start.addingTimeInterval(Double($0) * 60), model: "m", sessionID: "s\($0 % 3)", tokens: TokenCounts(input: 1_000)) }
        let profile = WorkloadProfile.build(events: events, now: F.now)
        #expect(profile.peakConcurrentSessions == 3); #expect(profile.bursts.count == 1); #expect(profile.bursts.first?.requests == 40)
    }

    @Test func demoAccountGivesTheDocumentedSaving() throws {
        let dashboard = Dashboard(DemoData.make(now: F.now).input(now: F.now))
        #expect(dashboard.spend.monthly == 4_954); #expect(dashboard.spend.annual == 59_448)
        let best = try #require(dashboard.report.evaluation(DemoData.samplePlanID))
        #expect(best.verdict == .covers); #expect(best.savings == Savings(current: 4_954, proposed: 3_499)); #expect(best.savings?.annual == 17_460)
    }
}

@Suite("Prices and discovery") struct DiscoveryTests {
    private let source = PricingSource(id: "copilot-plans", provider: .copilot, title: "Copilot", url: URL(string: "https://x.test")!, reader: .copilotPlans)
    private func outcome(_ plans: [ObservedPlan], at text: String = "2027-01-08") -> SourceOutcome { var e = Extraction(); e.plans = plans; return SourceOutcome(source: source, result: .success(e), checkedAt: date(text)) }
    private func all(_ pro: Decimal = 10) -> [ObservedPlan] {
        [("copilot.pro", "Copilot Pro", pro, 15), ("copilot.pro-plus", "Copilot Pro+", 39, 70), ("copilot.max", "Copilot Max", 100, 200)].map { ObservedPlan(planID: $0.0, name: $0.1, prices: [ListPrice(.usd($0.2))], meteredUSD: $0.3) }
    }

    @Test func aConfirmedPriceRefreshesTheDateOnly() {
        var catalog = SeedCatalog.state
        #expect(catalog.apply(outcome(all())).isEmpty); #expect(catalog.plan("copilot.pro")?.verifiedAt == date("2027-01-08"))
    }

    @Test func aPriceDropIsRecordedOnceWithItsSource() throws {
        var catalog = SeedCatalog.state
        let events = catalog.apply(outcome(all(8)))
        #expect(events.map(\.kind) == [.priceDrop]); #expect(events.first?.url == source.url)
        #expect(catalog.plan("copilot.pro")?.prices.first?.money == .usd(8))
        let record = try #require(catalog.history.first { $0.planID == "copilot.pro" && $0.price.money == .usd(8) })
        #expect(record.source == source.url); #expect(record.observedAt == date("2027-01-08"))
        #expect(catalog.apply(outcome(all(8), at: "2027-01-15")).isEmpty)
    }

    @Test func implausiblePricesWaitForReview() {
        var catalog = SeedCatalog.state
        #expect(catalog.apply(outcome(all(1))).map(\.kind) == [.needsReview]); #expect(catalog.plan("copilot.pro")?.prices.first?.money == .usd(10))
    }

    @Test func changedLimitsAndNewPlansAreNoticed() {
        var catalog = SeedCatalog.state, plans = all()
        plans[0].meteredUSD = 20; plans.append(ObservedPlan(planID: "copilot.team-of-one", name: "Copilot Solo", prices: [ListPrice(.usd(15))], meteredUSD: 25))
        #expect(Set(catalog.apply(outcome(plans)).map(\.kind)) == [.allowanceChange, .newPlan])
    }

    @Test func aMissingPlanIsFlaggedButKept() {
        var catalog = SeedCatalog.state
        #expect(catalog.apply(outcome(Array(all().dropLast()))).map(\.kind) == [.planMissing])
        #expect(catalog.plan("copilot.max")?.verification == .ambiguous); #expect(catalog.plan("copilot.max")?.prices.first?.money == .usd(100))
    }

    @Test func offlineKeepsTheLastVerifiedCatalogue() async {
        var catalog = SeedCatalog.state
        let before = catalog.plans
        for outcome in await DiscoveryEngine(transport: FakeTransport()).check(catalog.sources, now: date("2027-02-01")) { #expect(catalog.apply(outcome).isEmpty) }
        #expect(catalog.plans == before); #expect(catalog.status.count == SeedCatalog.sources.count); #expect(catalog.status.values.allSatisfy { $0.health == .failed && $0.lastSuccess == nil })
        #expect(catalog.plan("claude.pro")?.isStale(now: date("2027-02-01")) == true)
    }

    @Test func aRedesignedPageIsReportedNotGuessed() async {
        var catalog = SeedCatalog.state
        let pages = FakeTransport(pages: ["https://claude.com/pricing": (200, "<html><body><h1>Plans</h1><p>Talk to sales</p></body></html>")])
        for outcome in await DiscoveryEngine(transport: pages).check(catalog.sources.filter { $0.id == "claude-plans" }, now: date("2027-01-08")) { _ = catalog.apply(outcome) }
        #expect(catalog.status["claude-plans"]?.health == .layoutChanged); #expect(catalog.plan("claude.pro")?.prices.first?.money == .usd(20))
    }

    @Test func scriptsNeverHideThePage() {
        #expect(HTMLText.lines("<p>Before</p><script>if (a<b && c>\"d\") { x = '<div'; }</script><h2>Pro</h2><p>$20</p>") == ["Before", "Pro", "$20"])
    }

    @Test func aCheckoutPriceOverridesTheListPrice() {
        var catalog = SeedCatalog.state
        catalog.setCheckoutPrice(ListPrice(.inr(2_399), tax: .inclusive), for: "claude.pro", now: F.now)
        let result = Evaluator(profile: .build(events: [], now: F.now), catalog: catalog, subscriptions: [], cost: CostEngine(policy: F.policy), budget: 4_954, now: F.now).evaluate(catalog.plan("claude.pro")!)
        #expect(result.cost?.total == 2_399)
    }

    @Test func builtInPlansAllCiteASource() {
        #expect(SeedCatalog.plans.allSatisfy { !$0.sources.isEmpty }); #expect(Set(SeedCatalog.plans.map(\.id)).count == SeedCatalog.plans.count)
    }
}

@Suite("Analytics, alerts and schedule") struct AnalyticsTests {
    @Test func daysBeforeTrackingAreUnknown() {
        let usage = UsageAnalytics.compute(F.events(.anthropic, days: 3), tables: F.catalog([]).tables, now: F.now)
        #expect(usage.days.count == 3)
        let map = Heatmap(days: usage.days, value: { $0.tokens.total }, weeks: 4, now: F.now)
        #expect(map.cells.filter { $0.level == .unknown }.count == map.cells.count - 3); #expect(map.cells.last?.day == LocalClock.india.dayIndex(F.now))
    }

    @Test func quietDaysInsideTheRangeAreZero() {
        let usage = UsageAnalytics.compute([F.events(.anthropic, days: 1)[0], F.events(.anthropic, days: 5)[4]], tables: F.catalog([]).tables, now: F.now)
        #expect(usage.days.count == 5); #expect(usage.activeDays == 2); #expect(Heatmap(days: usage.days, value: { $0.tokens.total }, weeks: 2, now: F.now).cells.filter { $0.level == .none }.count == 3)
    }

    @Test func apiEquivalentLeavesUnknownModelsOut() {
        let events = F.events(.anthropic, days: 2, model: "claude-m") + F.events(.copilot, days: 1)
        var tables = F.catalog([]).tables
        for i in tables.indices { tables[i].rates["claude-known"] = tables[i].rates["m"] }
        let usage = UsageAnalytics.compute(events, tables: tables, now: F.now)
        #expect(usage.apiEquivalent.usd == 1); #expect(usage.apiEquivalent.unpricedTokens == 2_000_000)
    }

    @Test func eachFactNotifiesOnce() {
        let bundle = DemoData.make(now: F.now), dashboard = Dashboard(bundle.input(now: F.now)), preferences = AlertPreferences()
        let hot = [QuotaReading(provider: .anthropic, window: .fiveHour, usedPercent: 85, resetsAt: F.now.addingTimeInterval(3_600), observedAt: F.now.addingTimeInterval(-60))]
        let first = AlertRules.evaluate(dashboard, readings: hot, market: [], preferences: preferences, delivered: [])
        #expect(Set(first.map(\.kind)).isSuperset(of: [.limit, .renewal, .savings, .underused]))
        #expect(AlertRules.evaluate(dashboard, readings: hot, market: [], preferences: preferences, delivered: Set(first.map(\.id))).isEmpty)
        var quiet = preferences; quiet.enabled = [.renewal]
        #expect(AlertRules.evaluate(dashboard, readings: hot, market: [], preferences: quiet, delivered: []).allSatisfy { $0.kind == .renewal })
    }

    @Test func resetAlertOnlyAfterANearLimitWindow() {
        let dashboard = Dashboard(DemoData.make(now: F.now).input(now: F.now)), reset = F.now.addingTimeInterval(-600)
        func alerts(_ used: Double) -> [AlertKind] {
            AlertRules.evaluate(dashboard, readings: [QuotaReading(provider: .anthropic, window: .fiveHour, usedPercent: used, resetsAt: reset, observedAt: reset.addingTimeInterval(-900))], market: [], preferences: .init(), delivered: []).map(\.kind)
        }
        #expect(alerts(92).contains(.reset)); #expect(!alerts(30).contains(.reset)); #expect(!alerts(92).contains(.limit))
    }

    @Test func missedChecksAreDueAfterSleep() {
        var policy = RefreshPolicy()
        #expect(Set(policy.due(now: F.now)) == Set(RefreshTask.allCases))
        for task in RefreshTask.allCases { policy.record(task, succeeded: true, at: F.now) }
        #expect(policy.due(now: F.now.addingTimeInterval(29)).isEmpty)
        #expect(policy.due(now: F.now.addingTimeInterval(30)) == [.claudeLimits])
        #expect(policy.due(now: F.now.addingTimeInterval(8 * 86_400)).contains(.market))
        #expect(!policy.isDue(.market, now: F.now.addingTimeInterval(6 * 86_400)))
    }

    @Test func failuresBackOffButNeverPastTheSchedule() {
        var policy = RefreshPolicy()
        policy.record(.market, succeeded: false, at: F.now)
        #expect(policy.isDue(.market, now: F.now.addingTimeInterval(301))); #expect(!policy.isDue(.market, now: F.now.addingTimeInterval(200)))
        policy.record(.market, succeeded: false, at: F.now)
        #expect(!policy.isDue(.market, now: F.now.addingTimeInterval(400)))
        policy.record(.market, succeeded: true, at: F.now)
        #expect(policy.failures[.market] == nil)
    }

    @Test func exportHoldsNoCredentials() throws {
        let bundle = DemoData.make(now: F.now)
        let text = String(decoding: try ExportBundle(exportedAt: F.now, subscriptions: bundle.subscriptions, invoices: bundle.invoices, usage: Array(bundle.events.prefix(2)), limits: [], catalog: bundle.catalog, preferences: bundle.preferences).json(), as: UTF8.self)
        #expect(!text.lowercased().contains("token\"")); #expect(!text.contains("github_pat"))
        let restored = try { let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601; return try decoder.decode(ExportBundle.self, from: Data(text.utf8)) }()
        #expect(restored.subscriptions.count == 4)
    }
}

@Suite("Merger geometry") struct MergerTests {
    private let size = CGSize(width: 1_000, height: 400)
    private func shape(_ input: MergerInput) -> [Ribbon.Role: CGFloat] { Dictionary(uniqueKeysWithValues: MergerGeometry(input, size: size).ribbons.map { ($0.role, $0.thickness) }) }

    @Test func widthIsProportionalToSpend() throws {
        let ribbons = shape(MergerInput(sources: [2_400, 1_200, 654]))
        #expect(abs(try #require(ribbons[.source(0)]) / (try #require(ribbons[.source(1)])) - 2) < 0.001)
    }

    @Test func moneyIsConserved() throws {
        let ribbons = shape(MergerInput(sources: [4_300, 654], plan: 3_499, extra: 0, merge: 1))
        let inflow = try #require(ribbons[.source(0)]) + (try #require(ribbons[.source(1)])), outflow = try #require(ribbons[.plan]) + (try #require(ribbons[.savings]))
        #expect(abs(inflow - outflow) < 0.01); #expect(abs(try #require(ribbons[.savings]) / inflow - 1_455 / 4_954) < 0.001)
        #expect(ribbons[.added] == nil); #expect(ribbons[.continuing(0)] == nil)
    }

    @Test func dearerPlansShowAmberAndNoSaving() throws {
        let ribbons = shape(MergerInput(sources: [4_954], plan: 4_455, extra: 2_000, merge: 1))
        #expect(ribbons[.savings] == nil); #expect(ribbons[.added] != nil); #expect(ribbons[.extra] != nil)
        let inflow = try #require(ribbons[.source(0)]) + (try #require(ribbons[.added])), outflow = try #require(ribbons[.plan]) + (try #require(ribbons[.extra]))
        #expect(abs(inflow - outflow) < 0.01)
    }

    @Test func motionIsContinuous() {
        var previous = MergerGeometry(MergerInput(sources: [4_300, 654], plan: 3_499, merge: 0), size: size).savingsAnchor.y
        for step in 1...100 {
            let y = MergerGeometry(MergerInput(sources: [4_300, 654], plan: 3_499, merge: Double(step) / 100), size: size).savingsAnchor.y
            #expect(abs(y - previous) < 4); previous = y
        }
        #expect(MergerInput(sources: [4_300, 654], plan: 3_499, merge: 0).shownTotal == 4_954); #expect(MergerInput(sources: [4_300, 654], plan: 3_499, merge: 1).shownTotal == 3_499)
        // Halfway through, the plan price is animating too. The figures on screen must still add up.
        for step in 0...20 {
            let t = Double(step) / 20, frame = MergerInput(sources: [4_300, 654], plan: 4_954 - 1_455 * t, extra: 200 * t, merge: t)
            #expect(abs(frame.shownTotal + frame.shownSaving - 4_954) < 0.001); #expect(abs(frame.shownPlan + frame.shownExtra - frame.shownTotal) < 0.001)
            #expect(frame.shownPlan >= 3_499 - 0.001 && frame.shownPlan <= 4_954.001)
        }
        let settled = MergerInput(sources: [4_300, 654], plan: 3_499, extra: 200, merge: 1)
        #expect(settled.shownSaving == 1_255); #expect(settled.shownPlan == 3_499); #expect(settled.shownExtra == 200)
    }
    @Test func axesFitTheirData() {
        #expect(AxisScale(upTo: 5_404).ticks == [0, 2_000, 4_000, 6_000]); #expect(AxisScale(upTo: 4_954).ticks == [0, 2_000, 4_000, 6_000])
        #expect(AxisScale(upTo: 1_500).ticks == [0, 500, 1_000, 1_500]); #expect(AxisScale(upTo: 120_000).ticks == [0, 50_000, 100_000, 150_000])
        #expect(AxisScale(upTo: 0).ticks == [0, 1]); #expect(AxisScale(upTo: 1).top >= 1)
    }
    @Test("Nothing jumps when a saving or an extra charge first appears") func opensGradually() {
        func planY(plan: Double, extra: Double) -> CGFloat { MergerGeometry(MergerInput(sources: [4_954], plan: plan, extra: extra, merge: 1), size: size).planAnchor.y }
        #expect(abs(planY(plan: 4_954, extra: 0) - planY(plan: 4_953, extra: 0)) < 1)
        #expect(abs(planY(plan: 3_499, extra: 0) - planY(plan: 3_499, extra: 1)) < 1)
    }

    @Test func settingsFromAnOlderVersionStillOpen() throws {
        var saved = Preferences(); saved.budget = 3_000; saved.requirements[.mcp] = .mandatory; saved.policy.taxRate = Decimal(string: "0.12")!
        saved.hourlyValue = Decimal(string: "1234.56")!; saved.hoursSaved = Decimal(string: "0.1")!; saved.claudeFolder = "/tmp/x"; saved.alertsSeenAt = Date(timeIntervalSince1970: 1_798_000_000)
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(saved)) == saved)
        // A file from before some settings existed keeps the defaults for those, and every amount stays exact.
        let old = #"{"budget":3000.55,"policy":{"rate":{"inrPerUSD":93.53,"date":0,"source":"ECB"},"taxRate":0.18,"foreignFeeRate":0.035},"hasOnboarded":true}"#
        let opened = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(opened.budget == Decimal(string: "3000.55")); #expect(opened.policy.rate?.inrPerUSD == Decimal(string: "93.53")); #expect(opened.policy.foreignFeeRate == Decimal(string: "0.035"))
        #expect(opened.hasOnboarded && opened.marketEnabled && opened.menuBarShowsLimit); #expect(opened.requirements == Requirement.defaults)
    }
}
