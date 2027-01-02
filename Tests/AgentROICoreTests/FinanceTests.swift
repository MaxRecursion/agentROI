import Foundation
import Testing
@testable import AgentROICore

@Suite("Money") struct FinanceTests {
    let engine = CostEngine(policy: Fixture.policy)

    @Test func baselineAddsUp() {
        let items = [Fixture.subscription(.other, 4_300), Fixture.subscription(.cursor, 654)]
        #expect(engine.personalMonthly(items) == 4_954)
        #expect(SpendSummary.compute(subscriptions: items, invoices: [], events: [], cost: engine, now: Fixture.now).annual == 59_448)
    }

    @Test func fictionalReplacementSavings() {
        let saving = Savings(current: 4_954, proposed: 3_499)
        #expect(saving.monthly == 1_455)
        #expect(saving.annual == 17_460)
    }

    @Test func decimalStaysExact() {
        let parts = (0..<10).map { _ in Fixture.subscription(.other, d("0.1")) }
        #expect(engine.personalMonthly(parts) == 1)
    }

    @Test func indianFormatting() {
        #expect(INRFormat.string(59_448) == "₹59,448")
        #expect(INRFormat.string(1_234_567) == "₹12,34,567")
        #expect(INRFormat.string(123_456_789) == "₹12,34,56,789")
        #expect(INRFormat.string(-1_455) == "-₹1,455" || INRFormat.string(-1_455) == "−₹1,455")
        #expect(USDFormat.string(1_234) == "$1,234")
    }

    @Test func dollarsGainTaxThenForeignFee() throws {
        // $20 × 90 = 1,800. Tax 18% = 324. Fee 3.5% of 2,124 = 74.34.
        let cost = try #require(engine.monthly(.usd(20), tax: .exclusive))
        #expect(cost.base == 1_800); #expect(cost.tax == 324); #expect(cost.total == d("2198.34"))
        let inclusive = try #require(engine.monthly(.usd(20), tax: .inclusive))
        #expect(inclusive.tax == 0); #expect(inclusive.total == 1_863)
    }

    @Test func rupeePricesHaveNoForeignFee() throws {
        let cost = try #require(engine.monthly(.inr(649), tax: .inclusive))
        #expect(cost.total == 649)
    }

    @Test func unstatedTaxIsAddedAndFlagged() throws {
        let cost = try #require(engine.monthly(.inr(1_000), tax: .unspecified))
        #expect(cost.taxAssumed); #expect(cost.total == 1_180)
    }

    @Test func annualBillingIsSpreadOverTwelveMonths() {
        #expect(engine.monthly(.inr(12_000), cycle: .annual, tax: .inclusive)?.total == 1_000)
    }

    @Test func missingExchangeRateIsUnknownNotZero() {
        let offline = CostEngine(policy: CostPolicy(rate: nil))
        let item = Subscription(provider: .anthropic, name: "Claude", price: .usd(20), tax: .exclusive)
        #expect(offline.monthly(item) == nil)
        #expect(offline.unpriced([item]).count == 1)
    }

    @Test func poolIsNeverCountedTwice() throws {
        let members = [Fixture.subscription(.anthropic, 2_000), Fixture.subscription(.openAI, 1_500)]
        let allocated = try PoolAllocator.allocate(pool: 4_300, to: members)
        #expect(engine.personalMonthly(allocated) == 4_300)
        #expect(allocated.first { $0.isPlaceholder }?.price.amount == 800)
        // Assigning the remainder removes the placeholder.
        let complete = try PoolAllocator.allocate(pool: 4_300, to: members + [Fixture.subscription(.copilot, 800)])
        #expect(complete.allSatisfy { !$0.isPlaceholder })
        #expect(engine.personalMonthly(complete) == 4_300)
    }

    @Test func overAllocationIsRejected() {
        #expect(throws: AllocationError.overAllocated(by: 200)) { try PoolAllocator.allocate(pool: 4_300, to: [Fixture.subscription(.anthropic, 4_500)]) }
    }

    @Test func editingPoolMembersKeepsTheCombinedAmount() throws {
        let cost = CostEngine(policy: CostPolicy(rate: ExchangeRate(inrPerUSD: 90, date: Date(), source: "test")))
        let cursor = Fixture.subscription(.cursor, 654)
        func total(_ items: [Subscription]) -> Decimal { cost.personalMonthly(items) }
        var items = [cursor] + (try PoolAllocator.allocate(pool: 4_300, to: []))
        #expect(total(items) == 4_954)

        // A dollar plan leaves the pool at its landed rupee cost: $20 × 90 + 18% tax + 3.5% fee = ₹2,198.34.
        var claude = Subscription(provider: .anthropic, name: "Claude Pro", price: .usd(20), tax: .exclusive, fromPool: true)
        items = try PoolAllocator.upserting(claude, in: items, cost: cost)
        #expect(total(items) == 4_954)
        #expect(items.first(where: { $0.isPlaceholder })?.price.amount == Decimal(string: "2101.66"))

        // Changing its price moves the difference back to unassigned.
        claude.price = .inr(2_000); claude.tax = .inclusive
        items = try PoolAllocator.upserting(claude, in: items, cost: cost)
        #expect(total(items) == 4_954 && items.first(where: { $0.isPlaceholder })?.price.amount == 2_300)

        // Cancelling lowers the total. Deleting the record does not.
        claude.isActive = false
        #expect(total(try PoolAllocator.upserting(claude, in: items, cost: cost)) == 2_954)
        #expect(total(PoolAllocator.removing(claude.id, from: items, cost: cost)) == 4_954)

        // Something paid on top of the combined amount adds to it.
        #expect(total(try PoolAllocator.upserting(Fixture.subscription(.google, 500), in: items, cost: cost)) == 5_454)
        claude.price = .inr(4_301); claude.isActive = true
        #expect(throws: AllocationError.overAllocated(by: 1)) { try PoolAllocator.upserting(claude, in: items, cost: cost) }
    }

    @Test func employerPlansStayOutOfPersonalSpend() {
        let items = [Fixture.subscription(.cursor, 654), Fixture.subscription(.copilot, 3_500, sponsor: .employer)]
        let spend = SpendSummary.compute(subscriptions: items, invoices: [], events: [], cost: engine, now: Fixture.now)
        #expect(spend.monthly == 654); #expect(spend.employerMonthly == 3_500)
    }

    @Test func productivityNeedsBothInputs() {
        #expect(Productivity(hoursSaved: 10, hourlyValue: nil, monthlyCost: 4_954) == nil)
        #expect(Productivity(hoursSaved: 10, hourlyValue: 1_000, monthlyCost: 5_000)?.multiple == 2)
    }
}

@Suite("Billing periods") struct BillingTests {
    let clock = LocalClock.india

    @Test func monthEndRenewalsClampAndRecover() {
        let anchor = date("2026-01-31T06:00:00Z")
        func next(_ after: String) -> String { clock.format(BillingCalendar.nextRenewal(anchor: anchor, cycle: .monthly, after: date(after)), "yyyy-MM-dd") }
        #expect(next("2026-02-01T00:00:00Z") == "2026-02-28")
        #expect(next("2026-03-01T00:00:00Z") == "2026-03-31")
        #expect(next("2026-04-01T00:00:00Z") == "2026-04-30")
    }

    @Test func annualRenewalFromLeapDay() {
        let next = BillingCalendar.nextRenewal(anchor: date("2024-02-29T06:00:00Z"), cycle: .annual, after: date("2024-03-01T00:00:00Z"))
        #expect(clock.format(next, "yyyy-MM-dd") == "2025-02-28")
    }

    @Test func monthsFollowIndiaNotUTC() {
        // 31 December, 18:45 UTC is already 2027 in India.
        let interval = clock.monthInterval(containing: date("2026-12-31T18:45:00Z"))
        #expect(clock.format(interval.start, "yyyy-MM-dd") == "2027-01-01")
        #expect(clock.dayIndex(date("2026-12-31T18:45:00Z")) == clock.dayIndex(date("2026-12-31T18:15:00Z")) + 1)
    }

    @Test func copilotCreditsResetAtHalfPastFiveInIndia() {
        let reset = BillingCalendar.copilotReset(after: date("2026-12-20T00:00:00Z"))
        #expect(reset == date("2027-01-01T00:00:00Z"))
        #expect(clock.format(reset, "HH:mm") == "05:30")
    }

    @Test func extraChargesLandInTheirOwnMonth() {
        let invoices = [Invoice(provider: .cursor, date: date("2026-11-30T18:00:00Z"), base: .inr(654), additional: .inr(100)),   // 30 Nov, 11:30 pm
                        Invoice(provider: .cursor, date: date("2026-11-30T19:00:00Z"), base: .inr(654), additional: .inr(50))]    // 1 Dec, 12:30 am
        let spend = SpendSummary.compute(subscriptions: [Fixture.subscription(.cursor, 654)], invoices: invoices, events: [], cost: CostEngine(policy: Fixture.policy), now: Fixture.now)
        #expect(spend.additionalThisMonth == 50)
        #expect(spend.history.last?.invoiced == 704)
        #expect(spend.history.dropLast().last?.invoiced == 754)
    }

    @Test func noReportedExtrasMeansUnknown() {
        #expect(SpendSummary.compute(subscriptions: [Fixture.subscription(.cursor, 654)], invoices: [], events: [], cost: CostEngine(policy: Fixture.policy), now: Fixture.now).additionalThisMonth == nil)
    }

    @Test func typedAmountsAreRead() {
        #expect(AmountText.parse("₹4,300") == 4_300)
        #expect(AmountText.parse(" 1,00,000.50 ") == Decimal(string: "100000.5"))
        #expect(AmountText.parse("$ 20") == 20)
        #expect(AmountText.parse("4300.") == 4_300)
        for bad in ["", ".", "-5", "12.3.4", "abc", "1e9", "٣"] { #expect(AmountText.parse(bad) == nil, "\(bad)") }
        #expect(AmountText.string(100_000) == "1,00,000" && AmountText.string(Decimal(string: "93.53")) == "93.53" && AmountText.string(nil) == "")
    }
}
