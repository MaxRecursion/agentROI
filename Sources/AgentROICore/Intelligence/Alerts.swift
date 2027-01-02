import Foundation

public struct Alert: Identifiable, Hashable, Codable, Sendable {
    /// Stable per occurrence, so the same fact never notifies twice.
    public var id: String
    public var kind: AlertKind
    public var title: String
    public var body: String
    public var at: Date
    public init(id: String, kind: AlertKind, title: String, body: String, at: Date) { self.id = id; self.kind = kind; self.title = title; self.body = body; self.at = at }
}

public enum AlertRules {
    public static func evaluate(_ dashboard: Dashboard, readings: [QuotaReading], market: [MarketEvent], preferences: AlertPreferences, delivered: Set<String>, clock: LocalClock = .india) -> [Alert] {
        let now = dashboard.now, catalog = dashboard.catalog, month = clock.format(now, "yyyy-MM")
        var out: [Alert] = []
        func add(_ kind: AlertKind, _ key: String, _ title: String, _ body: String) {
            let id = kind.rawValue + "|" + key
            if preferences.enabled.contains(kind), !delivered.contains(id), !out.contains(where: { $0.id == id }) { out.append(Alert(id: id, kind: kind, title: title, body: body, at: now)) }
        }

        for provider in Set(readings.map(\.provider)) {
            let name = catalog.descriptor(provider).name
            for window in Set(readings.filter { $0.provider == provider }.map(\.window)) {
                switch QuotaStatus.resolve(readings, provider: provider, window: window, now: now) {
                case .live(let percent, let resetsAt, _) where percent >= preferences.limitThreshold:
                    let reset = resetsAt.map { " It resets \(clock.format($0, window.minutes <= 1_440 ? "h:mm a" : "EEE d MMM, h:mm a"))." } ?? ""
                    add(.limit, "\(provider.rawValue)|\(window.minutes)|\(Int(resetsAt?.timeIntervalSince1970 ?? 0) / 600)", "\(name): \(Int(percent))% of your \(window.title.lowercased()) limit used", "Save heavier work for later or switch to a lighter model.\(reset)")
                case .rolledOver(let at) where now.timeIntervalSince(at) < 6 * 3_600:
                    let peak = readings.filter { $0.provider == provider && $0.window == window && $0.resetsAt.map { abs($0.timeIntervalSince(at)) < 900 } ?? false }.map(\.usedPercent).max() ?? 0
                    if peak >= preferences.limitThreshold { add(.reset, "\(provider.rawValue)|\(window.minutes)|\(Int(at.timeIntervalSince1970) / 600)", "\(name): \(window.title.lowercased()) limit reset", "You have the full allowance again.") }
                default: break
                }
            }
        }
        for renewal in dashboard.spend.renewals where (0...preferences.renewalLeadDays).contains(renewal.days) {
            let when = renewal.days == 0 ? "today" : renewal.days == 1 ? "tomorrow" : "in \(renewal.days) days"
            add(.renewal, "\(renewal.subscription.id)|\(clock.format(renewal.date, "yyyy-MM-dd"))", "\(renewal.subscription.name) renews \(when)", renewal.amount.map { "\(INRFormat.string($0)) on \(clock.format(renewal.date, "EEE d MMM"))." } ?? "On \(clock.format(renewal.date, "EEE d MMM")).")
        }
        for insight in dashboard.report.insights where insight.isUnderused && insight.observedDays >= 21 {
            add(.underused, "\(insight.id)|\(month)", "\(insight.name) is barely used", "\(insight.basis): \(Int(((insight.utilisation ?? 0) * 100).rounded()))%. It costs \(INRFormat.string(insight.monthly)) a month.")
        }
        // Savings are announced only when the engine would stand behind the switch.
        if let best = dashboard.report.first(.bestSingle), best.isDefinitive, let evaluation = dashboard.report.evaluation(best.planID), !evaluation.isCurrent, let saving = evaluation.savings, saving.monthly >= preferences.minimumSaving {
            add(.savings, "\(evaluation.id)|\(month)", "You could save \(INRFormat.string(saving.monthly)) a month", "\(evaluation.plan.name) covers your last 30 days. That's \(INRFormat.string(saving.annual)) a year.")
        }
        for event in market {
            switch event.kind {
            case .priceDrop, .priceRise, .allowanceChange, .planMissing: add(.price, event.id, event.title, event.detail)
            case .newPlan:
                guard let evaluation = dashboard.report.evaluation(event.planID), evaluation.fits(dashboard.evaluator.budget), evaluation.missingMandatory.isEmpty else { continue }
                add(.betterPlan, event.id, event.title, "\(event.detail) It fits your budget. Open Alternatives to compare it.")
            default: break
            }
        }
        return out
    }
}
