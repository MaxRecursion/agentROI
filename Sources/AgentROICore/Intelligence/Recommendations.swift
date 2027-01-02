import Foundation

public struct Headline: Hashable, Sendable {
    public enum Answer: String, Sendable { case yes, no, likely, unproven, noData }
    public var answer: Answer
    public var title: String
    public var detail: String
    public var planID: String?
}

public struct Recommendation: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case bestSingle, cheapest, mostCapacity, paidPlusFree, retain, underused, keep, insufficient
        public var title: String {
            switch self {
            case .bestSingle: "Best single subscription in budget"
            case .cheapest: "Cheapest that covers your work"
            case .mostCapacity: "Most capacity in budget"
            case .paidPlusFree: "One paid plan plus free tools"
            case .retain: "Best current plan to keep"
            case .underused: "Underused subscriptions"
            case .keep: "Keep your current setup"
            case .insufficient: "Not enough evidence to switch"
            }
        }
    }
    public var kind: Kind
    public var title: String
    public var detail: String
    public var planID: String?
    public var addOnID: String?
    /// False means "worth testing", never "switch now".
    public var isDefinitive: Bool
    public var id: String { kind.rawValue + "|" + (planID ?? title) }
}

public struct SubscriptionInsight: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var provider: ProviderID
    public var name: String
    public var monthly: Decimal
    /// What the share of use is measured against. Days aren't an allowance, so they never become a rupee figure.
    public enum Measure: String, Hashable, Sendable { case weeklyLimit, credits, days, tooEarly, none }
    public var utilisation: Double?
    public var measure: Measure
    public var basis: String {
        switch measure {
        case .weeklyLimit: "The share shown is the highest weekly limit reading of the last 30 days."
        case .credits: "The share shown is the AI credits used over the last 30 days, out of the plan's monthly allowance."
        case .days: "This plan's limit can't be read, so the days you used it are shown instead."
        case .tooEarly: "A share appears after two weeks of tracking."
        case .none: "No usage data yet."
        }
    }
    /// The share of use in words that say what it is a share of.
    public var usage: String {
        guard let utilisation else { return "Use unknown" }
        let percent = "\(Int((utilisation * 100).rounded()))%"
        switch measure {
        case .weeklyLimit: return "\(percent) of weekly limit"
        case .credits: return "\(percent) of credits"
        default: return "Used \(activeDays ?? 0) of \(observedDays) days"
        }
    }
    public var activeDays: Int?
    public var observedDays: Int
    public var costPerActiveDay: Decimal?
    public var costPerSession: Decimal?
    public var costPerMillionFreshTokens: Decimal?
    /// Estimate: the share of the price matching unused allowance.
    public var unusedValue: Decimal?
    public var isUnderused: Bool
}

public struct Report: Sendable {
    public var headline: Headline
    public var recommendations: [Recommendation]
    public var evaluations: [PlanEvaluation]
    public var insights: [SubscriptionInsight]
    public var gaps: [EvidenceGap]
    public func evaluation(_ id: String?) -> PlanEvaluation? { evaluations.first { $0.id == id } }
    public func first(_ kind: Recommendation.Kind) -> Recommendation? { recommendations.first { $0.kind == kind } }
}

extension Evaluator {
    /// Switching for less than this isn't worth the disruption.
    static let meaningfulSaving: Decimal = 250

    public func insights() -> [SubscriptionInsight] {
        subscriptions.filter { $0.sponsor == .personal && !$0.isPlaceholder }.map { subscription in
            let price = cost.monthly(subscription)?.total ?? 0, work = profile.workload(subscription.provider), plan = catalog.plan(subscription.planID)
            var used: Double?, measure = SubscriptionInsight.Measure.none
            if let work, work.observedDays > 0 || !work.quotaPeaks.isEmpty {
                if let peak = work.quotaPeaks[.weekly], work.quotaWeeksObserved >= 2 { used = min(1, peak / 100); measure = .weeklyLimit }
                else if case .metered(let included, _, _)? = plan?.allowance, let credits = work.credits, work.observedDays >= Self.minimumDays {
                    used = min(1, (credits / 100 / included).double * 30 / Double(work.observedDays)); measure = .credits
                } else if work.observedDays >= 14 { used = Double(work.activeDays) / Double(work.observedDays); measure = .days }
                else { measure = .tooEarly }
            }
            let active = work.flatMap { $0.observedDays >= Self.minimumDays ? $0.activeDays : nil }, share = Decimal(work?.observedDays ?? 0) / 30
            func per(_ count: Int?) -> Decimal? { count.flatMap { $0 > 0 ? (price * share / Decimal($0)).rounded() : nil } }
            let fresh = work?.tokens.fresh ?? 0
            return SubscriptionInsight(id: subscription.id, provider: subscription.provider, name: subscription.name, monthly: price, utilisation: used, measure: measure,
                                       activeDays: active, observedDays: work?.observedDays ?? 0, costPerActiveDay: per(active), costPerSession: per(work.flatMap { $0.observedDays >= Self.minimumDays ? $0.sessions : nil }),
                                       costPerMillionFreshTokens: fresh > 100_000 ? (price * share * 1_000_000 / Decimal(fresh)).rounded() : nil,
                                       unusedValue: measure == .weeklyLimit || measure == .credits ? used.map { (price * Decimal(1 - $0)).rounded(0) } : nil, isUnderused: (used ?? 1) < 0.25 && price > 0)
        }
    }

    public func report(scale: Double = 1) -> Report {
        let evaluations = all(scale: scale), insights = insights()
        // Free tiers are add-ons, and plans nobody can buy any more only count if you already have them.
        let paid = evaluations.filter { !$0.plan.isFree && $0.isPurchasable }
        let proven = paid.filter { $0.verdict.isProven }
        let provenInBudget = proven.filter { $0.fits(budget) }.sorted { ($0.confidence, $0.fit, $0.savings?.monthly ?? 0) > ($1.confidence, $1.fit, $1.savings?.monthly ?? 0) }
        let worthTesting = paid.filter { $0.verdict == .trialNeeded && $0.fits(budget) }.sorted { a, b in
            abs(a.promise - b.promise) < 0.005 ? (a.proposedMonthly ?? 0) < (b.proposedMonthly ?? 0) : a.promise > b.promise
        }
        // These gaps say how much work there is. The others only sharpen details, and plans they affect already show as unproven.
        let blocking = gaps.filter { ![.pickPlan, .exclude, .enableLimits].contains($0.fix) }
        var out: [Recommendation] = []
        func money(_ e: PlanEvaluation) -> String {
            guard let saving = e.savings?.monthly, let total = e.proposedMonthly else { return "" }
            let extra = (e.extraMonthly ?? 0) > 0 ? ", including \(INRFormat.string(e.extraMonthly!)) of expected extra usage" : ""
            return "\(INRFormat.string(total)) a month\(extra). " + (saving >= 0 ? "Saves \(INRFormat.string(saving)) a month." : "Costs \(INRFormat.string(-saving)) more a month.")
        }

        let best = provenInBudget.first
        if let best {
            let solid = blocking.isEmpty && best.confidence >= .medium
            out.append(.init(kind: .bestSingle, title: best.plan.name, detail: money(best), planID: best.id, addOnID: nil, isDefinitive: solid))
        } else if let candidate = worthTesting.first {
            out.append(.init(kind: .bestSingle, title: "Test \(candidate.plan.name) first", detail: "\(money(candidate)) \(unproven(candidate))", planID: candidate.id, addOnID: nil, isDefinitive: false))
        }
        if let cheapest = proven.min(by: { ($0.proposedMonthly ?? .greatestFiniteMagnitude) < ($1.proposedMonthly ?? .greatestFiniteMagnitude) }) {
            out.append(.init(kind: .cheapest, title: cheapest.plan.name, detail: money(cheapest) + (cheapest.fits(budget) ? "" : " That's over your budget."), planID: cheapest.id, addOnID: nil, isDefinitive: blocking.isEmpty && cheapest.confidence >= .medium))
        }
        if let roomy = paid.filter({ $0.fits(budget) && $0.utilisation != nil && !$0.isPartial && $0.missingMandatory.isEmpty }).min(by: { $0.utilisation! < $1.utilisation! }) {
            let headroom = roomy.utilisation! > 0 ? String(format: "%.1f× your current workload", scale / roomy.utilisation!) : "far more than you use"
            out.append(.init(kind: .mostCapacity, title: roomy.plan.name, detail: "Room for \(headroom), among plans whose limits can be compared.", planID: roomy.id, addOnID: nil, isDefinitive: false))
        }
        if let base = best ?? worthTesting.first {
            let gapsToFill = Capability.allCases.filter { requirements[$0] != .ignored && !base.plan.fact($0).isAvailable }.sorted { $0.weight > $1.weight }
            let free = evaluations.filter { $0.plan.isFree && $0.plan.provider != base.plan.provider && $0.isPurchasable }
            // Prefer the free tier that fills the most valuable gap most completely.
            let choice = free.compactMap { tool -> (PlanEvaluation, [Capability], Double)? in
                let fills = gapsToFill.filter { tool.plan.fact($0).isAvailable }
                return fills.isEmpty ? nil : (tool, fills, fills.reduce(0) { $0 + $1.weight * (tool.plan.fact($1).level == .yes ? 1 : 0.5) })
            }.max { $0.2 < $1.2 }
            if let (tool, fills, _) = choice {
                out.append(.init(kind: .paidPlusFree, title: "\(base.plan.name) + \(tool.plan.name)", detail: "\(tool.plan.name) adds \(Phrase.list(fills.prefix(3).map { $0.title.lowercased() })) at no cost.",
                                 planID: base.id, addOnID: tool.id, isDefinitive: best != nil && blocking.isEmpty && base.confidence >= .medium))
            }
        }
        if let keep = insights.filter({ $0.activeDays != nil }).max(by: { ($0.utilisation ?? 0) + Double($0.activeDays ?? 0) / 30 < ($1.utilisation ?? 0) + Double($1.activeDays ?? 0) / 30 }), (keep.activeDays ?? 0) > 0 {
            let level = keep.utilisation.map { ", \($0 >= 0.995 ? "reaching" : "peaking at") \(Self.percent($0)) (\(keep.basis.lowercased()))" } ?? ""
            out.append(.init(kind: .retain, title: keep.name, detail: "Used on \(keep.activeDays ?? 0) of \(keep.observedDays) days\(level).", planID: subscriptions.first { $0.id == keep.id }?.planID, addOnID: nil, isDefinitive: keep.observedDays >= 14))
        }
        for idle in insights.filter(\.isUnderused) {
            out.append(.init(kind: .underused, title: idle.name, detail: "\(idle.basis): \(Self.percent(idle.utilisation ?? 0)). \(idle.unusedValue.map { "About \(INRFormat.string($0)) a month of its price goes unused." } ?? "It costs \(INRFormat.string(idle.monthly)) a month.")", planID: subscriptions.first { $0.id == idle.id }?.planID, addOnID: nil, isDefinitive: idle.observedDays >= Self.solidDays))
        }
        let bestSaving = best?.savings?.monthly ?? 0
        if blocking.isEmpty, best == nil || best!.isCurrent || bestSaving < Self.meaningfulSaving {
            out.append(.init(kind: .keep, title: "Stay with what you have", detail: best == nil ? "No single plan is shown to cover all your work within \(INRFormat.string(budget))." : "The best alternative saves only \(INRFormat.string(max(0, bestSaving))) a month.", planID: nil, addOnID: nil, isDefinitive: best != nil))
        }
        if !blocking.isEmpty {
            out.append(.init(kind: .insufficient, title: "\(gaps.count) \(gaps.count == 1 ? "thing" : "things") still missing", detail: gaps.map(\.title).joined(separator: ". ") + ".", planID: nil, addOnID: nil, isDefinitive: false))
        }
        return Report(headline: headline(best: best, test: worthTesting.first, paid: paid, blocking: blocking), recommendations: out, evaluations: evaluations, insights: insights, gaps: gaps)
    }

    /// Says exactly which part is measured and which isn't.
    private func unproven(_ e: PlanEvaluation) -> String {
        let names = Phrase.list(e.unmeasured.map { catalog.descriptor($0).name })
        guard let used = e.utilisation else { return "Its limits can't be compared with your usage on paper." }
        return "The work we can measure would use \(Self.percent(used)) of it, but \(names) work can't be converted."
    }

    private func headline(best: PlanEvaluation?, test: PlanEvaluation?, paid: [PlanEvaluation], blocking: [EvidenceGap]) -> Headline {
        let limit = INRFormat.string(budget)
        guard profile.activeDays > 0 else {
            return Headline(answer: .noData, title: "No usage to judge yet", detail: "Connect Claude Code, Copilot or Cursor and this answers itself from your real work.", planID: test?.id)
        }
        if let best {
            let total = best.proposedMonthly.map { INRFormat.string($0) } ?? ""
            if blocking.isEmpty, best.confidence >= .medium { return Headline(answer: .yes, title: "Yes. \(best.plan.name) can", detail: "It covers your last 30 days for \(total) a month.", planID: best.id) }
            return Headline(answer: .likely, title: "Probably. \(best.plan.name) fits what we can see", detail: blocking.first?.title ?? "There isn't enough history to be sure yet.", planID: best.id)
        }
        if let test { return Headline(answer: .unproven, title: "Not proven yet", detail: "\(test.plan.name) is the one to test. It fits \(limit). \(unproven(test))", planID: test.id) }
        if let close = paid.filter({ $0.verdict.isProven }).min(by: { ($0.proposedMonthly ?? .greatestFiniteMagnitude) < ($1.proposedMonthly ?? .greatestFiniteMagnitude) }), let total = close.proposedMonthly {
            return Headline(answer: .no, title: "Not within \(limit)", detail: "\(close.plan.name) covers it, at \(INRFormat.string(total)) a month.", planID: close.id)
        }
        return Headline(answer: .no, title: "Not within \(limit)", detail: "No plan in budget meets your must-haves. Relax one in Settings to see more options.", planID: nil)
    }
}
