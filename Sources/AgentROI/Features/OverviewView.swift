import AgentROICore
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let dashboard = model.dashboard {
            Page(measure: 1_240) {
                VStack(alignment: .leading, spacing: Gap.xxl) {
                    hero(dashboard)
                    LiveUsage(dashboard: dashboard)
                    HStack(alignment: .top, spacing: Gap.xl) {
                        Suggestions(report: dashboard.report).frame(maxWidth: .infinity, alignment: .topLeading)
                        if !dashboard.report.gaps.isEmpty { MissingEvidence(gaps: dashboard.report.gaps).frame(width: 360) }
                    }
                }
            }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func hero(_ dashboard: Dashboard) -> some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            AnswerHeader(headline: dashboard.report.headline, budget: dashboard.evaluator.budget, evaluation: dashboard.report.evaluation(dashboard.report.headline.planID))
            if dashboard.spend.monthly > 0 {
                ChosenMerger().frame(height: 330)
                PlanDock(report: dashboard.report)
                HStack(alignment: .top, spacing: Gap.xl) {
                    WorkloadControl().frame(maxWidth: .infinity)
                    SelectedPlanFacts().frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.top, Gap.s)
            } else {
                EmptyNote(symbol: "creditcard", title: "Add what you pay for", text: "Your subscriptions appear here as ribbons, each as wide as its price.", action: ("Add a subscription", { model.screen = .subscriptions }))
            }
        }
        .padding(.top, Gap.l)
        .pointerLight()
    }
}

/// Follows the chosen plan and the workload by itself, so moving the slider redraws the ribbons and not the whole screen.
private struct ChosenMerger: View {
    @Environment(AppModel.self) private var model
    // Only a new choice glides. The workload slider is followed directly.
    var body: some View { MergerView(sources: sources, target: target).animation(.merge, value: model.selectedPlanID) }

    private var sources: [MergerSource] {
        model.subscriptions.filter { $0.isActive && $0.sponsor == .personal }.compactMap { item in
            model.cost.monthly(item).map { MergerSource(id: item.id, name: item.name, color: item.isPlaceholder ? Ink.blue : model.descriptor(item.provider).color, amount: $0.total.double) }
        }.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }
    }
    private var target: MergerTarget? {
        guard let evaluation = model.selectedEvaluation, let cost = evaluation.cost else { return nil }
        return MergerTarget(name: evaluation.plan.name, color: model.descriptor(evaluation.plan.provider).color, plan: cost.total.double, extra: (evaluation.extraMonthly ?? 0).double, isCeiling: evaluation.extraMonthly == nil)
    }
}

/// The question this app exists for, and the most honest answer available today.
private struct AnswerHeader: View {
    var headline: Headline
    var budget: Decimal
    var evaluation: PlanEvaluation?
    @State private var showsReason = false
    var body: some View {
        HStack(alignment: .top, spacing: Gap.l) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Can one paid subscription handle your entire coding workload for \(INRFormat.string(budget)) a month or less?").font(.system(size: 13)).foregroundStyle(Ink.secondary)
                Text(headline.title).font(.system(size: 34, weight: .semibold)).foregroundStyle(Ink.text).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                Text(headline.detail).font(.system(size: 14)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 640, alignment: .leading)
            }
            Spacer(minLength: 0)
            if let evaluation {
                Button("Show the evidence") { showsReason.toggle() }.buttonStyle(QuietButtonStyle())
                    .popover(isPresented: $showsReason, arrowEdge: .bottom) { EvidenceView(evaluation: evaluation).frame(width: 420).padding(Gap.l) }
            }
        }
    }
}

/// Floating row of alternatives. The highlight slides to whichever one is being tried on.
private struct PlanDock: View {
    @Environment(AppModel.self) private var model
    var report: Report
    private struct Chosen: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }

    private var choices: [PlanEvaluation] {
        let order: [Verdict] = [.covers, .coversWithExtra, .trialNeeded, .falls, .missingFeature]
        return report.evaluations.filter { !$0.plan.isFree && $0.isPurchasable && $0.cost != nil && $0.verdict != .missingFeature }
            .sorted { a, b in
                let first = ((a.proposedMonthly ?? 0) <= model.preferences.budget ? 0 : 1, order.firstIndex(of: a.verdict) ?? 9, -a.fit)
                return first < ((b.proposedMonthly ?? 0) <= model.preferences.budget ? 0 : 1, order.firstIndex(of: b.verdict) ?? 9, -b.fit)
            }
    }
    var body: some View {
        let choices = Array(choices.prefix(9))
        HStack(spacing: Gap.s) {
            pill(nil)
            Rectangle().fill(Ink.hairline).frame(width: 1, height: 26)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) { ForEach(choices) { pill($0) } }
                    .backgroundPreferenceValue(Chosen.self) { anchor in
                        GeometryReader { proxy in ZStack { if let anchor { Highlight(frame: proxy[anchor]).transition(.opacity) } }.animation(.settle, value: anchor == nil) }
                    }
                    .padding(.trailing, Gap.l)
            }
            .mask { HStack(spacing: 0) { Rectangle(); LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 28) } }
            Button("Compare all") { model.screen = .alternatives }.buttonStyle(QuietButtonStyle())
        }
        .padding(6)
        .floatingGlass(radius: 22)
    }

    private func pill(_ evaluation: PlanEvaluation?) -> some View {
        // Asks for the plan and not its evaluation, which changes with every step of the workload slider.
        let isOn = evaluation.map { $0.id == model.selectedPlanID } ?? (model.catalog.plan(model.selectedPlanID) == nil)
        return Button { model.selectedPlanID = evaluation?.id ?? AppModel.today } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if let evaluation { Image(systemName: evaluation.verdict.symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(evaluation.verdict.color) }
                    Text(evaluation?.plan.name ?? "Today").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text)
                }
                Text(INRFormat.string(evaluation?.cost?.total ?? model.dashboard?.spend.monthly ?? 0)).font(.figure(11, .medium)).foregroundStyle(Ink.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .anchorPreference(key: Chosen.self, value: .bounds) { isOn && evaluation != nil ? $0 : nil }
            .background { if evaluation == nil { GeometryReader { Highlight(frame: CGRect(origin: .zero, size: $0.size)) }.opacity(isOn ? 1 : 0).animation(.settle, value: isOn) } }
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.bare)
        .help(evaluation.map { "\($0.plan.name): \($0.verdict.title.lowercased())" } ?? "What you pay today")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One highlight for the whole row, drawn behind it. As a part of each button it was taken out and put back with every
/// choice, and all the labels it passed were laid out again on every frame.
private struct Highlight: View {
    var frame: CGRect
    private struct Outline: Shape {
        var frame: CGRect
        var radius: CGFloat
        var animatableData: CGRect.AnimatableData { get { frame.animatableData } set { frame.animatableData = newValue } }
        func path(in rect: CGRect) -> Path { Path(roundedRect: frame, cornerRadius: radius, style: .continuous) }
    }
    var body: some View {
        ZStack {
            Outline(frame: frame, radius: 15).fill(Ink.blue.opacity(0.18))
            Outline(frame: frame.insetBy(dx: 0.5, dy: 0.5), radius: 14.5).stroke(Ink.blue.opacity(0.55), lineWidth: 1)
        }
        .animation(.settle, value: frame).allowsHitTesting(false)
    }
}

/// Scales the last 30 days of real work. Everything on screen follows the slider continuously.
struct WorkloadControl: View {
    @Environment(AppModel.self) private var model
    private static let presets: [(Double, String)] = [(0.5, "Half"), (1, "Current"), (1.25, "+25%"), (1.5, "+50%"), (2, "Double")]
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Workload").font(.rowTitle).foregroundStyle(Ink.text)
                Spacer()
                RollingFigure(value: model.scale * 100, widest: "200%", format: { "\(Int($0.rounded()))%" }).font(.figure(15)).foregroundStyle(Ink.text)
                Text("of your last 30 days").font(.note).foregroundStyle(Ink.secondary)
            }
            Slider(value: Binding(get: { model.scale }, set: { value in
                // Settle onto the presets so "current" is easy to hit.
                let snapped = Self.presets.first { abs($0.0 - value) < 0.02 }?.0 ?? value
                // Everything follows the hand directly. Only a click further along the track glides there.
                withAnimation(abs(snapped - model.scale) > 0.1 ? .settle : nil) { model.scale = snapped }
            }), in: 0.5...2) { Text("Workload") }
                .labelsHidden().tint(Ink.blue)
                .accessibilityValue("\(Int((model.scale * 100).rounded())) percent of the last 30 days")
            TickRow(positions: Self.presets.map { ($0.0 - 0.5) / 1.5 }) {
                ForEach(Self.presets, id: \.0) { preset in
                    Button(preset.1) { withAnimation(.settle) { model.scale = preset.0 } }
                        .buttonStyle(.bare).font(.system(size: 11, weight: model.scale == preset.0 ? .semibold : .regular))
                        .foregroundStyle(model.scale == preset.0 ? Ink.blue : Ink.secondary)
                }
            }
        }
    }
}

/// How the selected plan copes, and what changes in capability.
private struct SelectedPlanFacts: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let evaluation = model.selectedEvaluation {
            VStack(alignment: .leading, spacing: Gap.m) {
                HStack(spacing: Gap.s) {
                    Image(systemName: evaluation.verdict.symbol).foregroundStyle(evaluation.verdict.color).contentTransition(.symbolEffect(.replace))
                    Text(evaluation.verdict.title).font(.rowTitle).foregroundStyle(Ink.text).contentTransition(.opacity).lineLimit(1).layoutPriority(1)
                    Spacer()
                    Steady(widest: "At least 1000% of its limit") { Text(useText(evaluation)).contentTransition(.numericText()) }.font(.figure(13, .medium)).foregroundStyle(Ink.secondary)
                }
                Meter(share: evaluation.utilisation, color: evaluation.utilisation.map { levelColor($0, base: Ink.blue) } ?? Ink.blue)
                CapabilityChanges(evaluation: evaluation)
                    .id(evaluation.id).transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
            }
            // Room for two rows of changes, so that what follows stays where it is from plan to plan.
            .frame(minHeight: 104, alignment: .topLeading).animation(.settle, value: evaluation.id)
        } else {
            Text("Pick a plan above to see what it would cost, save and change.").font(.system(size: 13)).foregroundStyle(Ink.secondary)
        }
    }
    private func useText(_ evaluation: PlanEvaluation) -> String {
        guard let share = evaluation.utilisation else { return "Limit use unknown" }
        return "\(evaluation.isPartial ? "At least " : "")\(Int((share * 100).rounded()))% of its limit"
    }
}

struct CapabilityChanges: View {
    var evaluation: PlanEvaluation
    var body: some View {
        if evaluation.gained.isEmpty && evaluation.lost.isEmpty {
            Text(evaluation.knowsCurrentPlans ? "No change in features." : "Choose which plans you have in Subscriptions to see what would change.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: Gap.s) {
                if !evaluation.gained.isEmpty { row("You gain", evaluation.gained, "plus", Ink.mint) }
                if !evaluation.lost.isEmpty { row("You lose", evaluation.lost, "minus", Ink.amber) }
                if !evaluation.knowsCurrentPlans { Text("Some of your current plans aren't chosen yet, so this may be incomplete.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }
    private func row(_ title: String, _ items: [Capability], _ symbol: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: Gap.s) {
            Text(title).font(.note).foregroundStyle(Ink.secondary).frame(width: 56, alignment: .leading).padding(.top, 3)
            FlowRow(spacing: 6) { ForEach(items) { Tag(text: $0.title, symbol: symbol, color: color).help($0.relevance) } }
        }
    }
}

// MARK: Live usage

struct LiveUsage: View {
    @Environment(AppModel.self) private var model
    var dashboard: Dashboard
    private var providers: [ProviderID] {
        let held = Set(model.subscriptions.filter { $0.isActive && !$0.isPlaceholder }.map(\.provider)).union(dashboard.byProvider.keys)
        return [.anthropic, .copilot, .openAI, .cursor].filter(held.contains)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            SectionHeader("Right now", "Limits and allowances as last reported by each provider") {
                Button { model.syncEverything() } label: { Label("Sync", systemImage: "arrow.clockwise") }.buttonStyle(QuietButtonStyle()).disabled(!model.busy.isEmpty || model.isDemo)
            }
            if providers.isEmpty {
                EmptyNote(symbol: "gauge.with.dots.needle.33percent", title: "Nothing connected yet", text: "Connect Claude Code or Copilot to see how close you are to each limit.", action: ("Open connections", { model.screen = .settings }))
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(providers.enumerated()), id: \.element) { index, id in
                        if index > 0 { divider }
                        ProviderLive(id: id, dashboard: dashboard).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    if !model.preferences.claudeEnabled && model.preferences.copilotLogin == nil {
                        divider
                        VStack(alignment: .leading, spacing: Gap.m) {
                            Text("Using Claude Code or Copilot?").font(.rowTitle).foregroundStyle(Ink.text)
                            Text("Connect them to see how close you are to each limit, and to test every plan against your real work.").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("Open connections") { model.screen = .settings }.buttonStyle(PrimaryButtonStyle())
                        }
                        .frame(maxWidth: 360, alignment: .topLeading).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private var divider: some View { Rectangle().fill(Ink.hairline).frame(width: 1).padding(.vertical, 4).padding(.horizontal, Gap.l) }
}

private struct ProviderLive: View {
    @Environment(AppModel.self) private var model
    var id: ProviderID
    var dashboard: Dashboard
    var body: some View {
        let provider = model.descriptor(id)
        VStack(alignment: .leading, spacing: Gap.m) {
            HStack(spacing: Gap.s) { ProviderMark(provider: provider, size: 22); Text(provider.name).font(.rowTitle).foregroundStyle(Ink.text) }
            HStack(alignment: .top, spacing: Gap.l) {
                switch id {
                case .anthropic: LimitRing(provider: id, window: .fiveHour); LimitRing(provider: id, window: .weekly)
                case .openAI: LimitRing(provider: id, window: .weekly)
                case .copilot: CreditRing(usage: dashboard.copilot, color: provider.color)
                default: CursorMonth(usage: dashboard.byProvider[id])
                }
            }
            SourceLine(id: id)
        }
    }
}

struct LimitRing: View {
    @Environment(AppModel.self) private var model
    var provider: ProviderID
    var window: QuotaWindow
    var size: CGFloat = 92
    var body: some View {
        // Re-resolved every minute so a window that has reset stops showing its old percentage.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let status = model.quota(provider, window, now: context.date)
            VStack(spacing: Gap.s) {
                UsageRing(share: share(status), color: model.descriptor(provider).color, width: size * 0.095) {
                    Text(label(status)).font(.figure(size * 0.23)).foregroundStyle(status.percent == nil ? Ink.tertiary : Ink.text).contentTransition(.numericText())
                }
                .frame(width: size, height: size)
                VStack(spacing: 1) {
                    Text(window.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.text)
                    detail(status).font(.small).foregroundStyle(Ink.secondary).lineLimit(1).fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
    private func share(_ status: QuotaStatus) -> Double? { if case .rolledOver = status { return 0 }; return status.percent.map { $0 / 100 } }
    private func label(_ status: QuotaStatus) -> String { if case .rolledOver = status { return "New" }; return status.percent.map { "\(Int($0.rounded()))%" } ?? "–" }
    @ViewBuilder private func detail(_ status: QuotaStatus) -> some View {
        switch status {
        case .live(_, let resetsAt?, _): HStack(spacing: 3) { Text("resets in"); Countdown(to: resetsAt) }
        case .live(_, nil, let seen): Text("seen \(When.ago(seen))")
        case .rolledOver(let at): Text("reset \(When.ago(at))")
        case .unknown: Text("not reported yet")
        }
    }
}

struct CreditRing: View {
    var usage: CreditUsage?
    var color: Color
    var size: CGFloat = 92
    var body: some View {
        VStack(spacing: Gap.s) {
            UsageRing(share: usage?.share, color: color, width: size * 0.095) {
                Text(usage?.share.map { "\(Int(($0 * 100).rounded()))%" } ?? "–").font(.figure(size * 0.23)).foregroundStyle(usage?.share == nil ? Ink.tertiary : Ink.text)
            }
            .frame(width: size, height: size)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.text)
                if let usage { HStack(spacing: 3) { Text("resets in"); Countdown(to: usage.resetsAt) }.font(.small).foregroundStyle(Ink.secondary).lineLimit(1).fixedSize() }
                else { Text("not reported yet").font(.small).foregroundStyle(Ink.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
    private var title: String {
        guard let usage else { return "AI credits" }
        let used = INRFormat.string(usage.used.rounded(0), symbol: false)
        return usage.included.map { "\(used) of \(INRFormat.string($0, symbol: false)) credits" } ?? "\(used) credits"
    }
}

private struct CursorMonth: View {
    var usage: UsageAnalytics?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(usage.map { TokenFormat.string($0.month.total) } ?? "–").font(.figure(26)).foregroundStyle(usage == nil ? Ink.tertiary : Ink.text).contentTransition(.numericText())
            Text(usage == nil ? "No usage imported" : "tokens in 30 days").font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.text)
            Text(usage == nil ? "Drop a usage CSV onto Subscriptions" : "No allowance is published, so what's left is unknown").font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 92, alignment: .center)
    }
}

/// Where the numbers above came from and how fresh they are.
struct SourceLine: View {
    @Environment(AppModel.self) private var model
    var id: ProviderID
    var body: some View {
        let states = Connection.allCases.filter { $0.provider == id }.compactMap { model.connections[$0] }, failed = states.first { $0.state == .failed }
        HStack(spacing: 5) {
            Circle().fill(failed != nil ? Ink.amber : states.contains { $0.state == .ok } ? Ink.mint : Ink.tertiary).frame(width: 6, height: 6)
            Text(failed?.message ?? states.compactMap(\.lastSuccess).max().map { "Synced \(When.ago($0))" } ?? "Not connected").font(.small).foregroundStyle(Ink.secondary).lineLimit(2)
        }
    }
}

// MARK: Suggestions and gaps

private struct Suggestions: View {
    @Environment(AppModel.self) private var model
    var report: Report
    /// The missing evidence has its own panel, so it is only listed here when there is nothing else to say.
    private var items: [Recommendation] {
        let advice = report.recommendations.filter { $0.kind != .insufficient }
        return advice.isEmpty ? report.recommendations : advice
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("What to do")
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Hairline() }
                    RecommendationRow(item: item) {
                        if let plan = item.planID, report.evaluation(plan) != nil { model.selectedPlanID = plan; if item.kind != .retain && item.kind != .underused { model.screen = .alternatives } }
                    }
                }
            }
        }
    }
}

struct RecommendationRow: View {
    var item: Recommendation
    var open: () -> Void
    @State private var isOver = false
    private var symbol: String {
        switch item.kind {
        case .bestSingle: "star"
        case .cheapest: "arrow.down.circle"
        case .mostCapacity: "gauge.with.dots.needle.67percent"
        case .paidPlusFree: "plus.circle"
        case .retain: "pin"
        case .underused: "moon.zzz"
        case .keep: "checkmark.seal"
        case .insufficient: "questionmark.circle"
        }
    }
    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: Gap.m) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(item.isDefinitive ? Ink.blue : Ink.tertiary).frame(width: 20).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.kind.title).font(.small).foregroundStyle(Ink.secondary)
                    Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.text)
                    Text(item.detail).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: Gap.s)
                if !item.isDefinitive && item.kind != .insufficient { Tag(text: "Not proven", symbol: nil) }
                if item.planID != nil { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.tertiary).opacity(isOver ? 1 : 0.35).padding(.top, 4) }
            }
            .padding(.vertical, Gap.m).contentShape(Rectangle())
        }
        .buttonStyle(.bare).allowsHitTesting(item.planID != nil).onHover { isOver = $0 }.animation(.touch, value: isOver)
    }
}

struct MissingEvidence: View {
    @Environment(AppModel.self) private var model
    var gaps: [EvidenceGap]
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("What would make this certain")
            ForEach(gaps) { gap in
                VStack(alignment: .leading, spacing: 5) {
                    Text(gap.title).font(.rowTitle).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
                    Text(gap.detail).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                    if let action = action(gap) { Button(action.0, action: action.1).buttonStyle(QuietButtonStyle(tint: Ink.blue)).padding(.top, 2) }
                }
                .padding(.bottom, Gap.s)
            }
        }
        .panel()
    }
    private func action(_ gap: EvidenceGap) -> (String, () -> Void)? {
        switch gap.fix {
        case .allocate: ("Assign it", { model.screen = .subscriptions })
        case .connectClaude: ("Connect Claude Code", { model.setClaudeUsage(true) })
        case .enableLimits: ("Track limits", { model.setClaudeLimits(true) })
        case .connectCopilot: ("Connect Copilot", { model.screen = .settings })
        case .connectCodex: ("Connect Codex", { model.setCodex(true) })
        case .importCursor: ("Import usage", { model.screen = .subscriptions })
        case .pickPlan: ("Choose the plan", { model.editing = model.subscriptions.first { $0.provider == gap.provider }; model.screen = .subscriptions })
        case .exclude: ("Leave it out", { if let id = gap.provider { model.edit { $0.excludedProviders.insert(id) } } })
        case .wait, .none: nil
        }
    }
}

/// Everything behind one plan's verdict, in the order a sceptical reader would ask.
struct EvidenceView: View {
    @Environment(AppModel.self) private var model
    var evaluation: PlanEvaluation
    var showsTitle = true
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            if showsTitle {
                HStack {
                    Text(evaluation.plan.name).font(.sectionTitle).foregroundStyle(Ink.text)
                    Spacer()
                    Tag(text: "\(evaluation.confidence.title) confidence", symbol: nil)
                }
            } else { Text("Evidence").font(.rowTitle).foregroundStyle(Ink.text) }
            VStack(alignment: .leading, spacing: Gap.s) {
                ForEach(evaluation.lines) { line in
                    HStack(alignment: .top, spacing: Gap.s) {
                        ProviderMark(provider: model.descriptor(line.provider), size: 18)
                        Text(line.explanation).font(.note).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Gap.s)
                        Text(line.utilisation.map { "\(Int(($0 * 100).rounded()))%" } ?? "Unknown").font(.figure(12, .medium)).foregroundStyle(Ink.secondary)
                    }
                }
            }
            Text(evaluation.plan.allowanceNote).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            if !evaluation.notes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(evaluation.notes, id: \.self) { Text($0).font(.small).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            SourceLinks(sources: evaluation.evidence)
            Text("Prices read \(When.day(evaluation.plan.verifiedAt)).").font(.small).foregroundStyle(Ink.tertiary)
        }
    }
}
