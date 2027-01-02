import Accessibility
import AgentROICore
import SwiftUI

struct AlternativesView: View {
    @Environment(AppModel.self) private var model
    @State private var mode = Mode.compare
    @State private var scope = Scope.budget
    @State private var order = Column.fit

    enum Mode: Hashable { case compare, features, advice }
    enum Scope: Hashable { case budget, paid, free }
    enum Column: Hashable { case fit, price, saving, use }

    var body: some View {
        ScreenScaffold("Alternatives", subtitle: "Every plan priced in rupees and tested against your own last 30 days") {
            SegmentBar(options: [(Mode.compare, "Compare"), (.features, "Features"), (.advice, "Advice")], selection: $mode)
        } content: {
            if let dashboard = model.dashboard {
                switch mode {
                case .compare: Fitted { compare(dashboard, $0) }.transition(.opacity)
                case .features: FeatureMatrix(dashboard: dashboard).transition(.opacity)
                case .advice: Advice(dashboard: dashboard).transition(.opacity)
                }
            }
        }
    }

    private func rows(_ dashboard: Dashboard, scale: Double) -> [PlanEvaluation] {
        let all = scale == 1 ? dashboard.report.evaluations : dashboard.evaluator.all(scale: scale)
        let inScope = all.filter { item in
            switch scope {
            case .budget: !item.plan.isFree && item.isPurchasable && item.fits(model.preferences.budget)
            case .paid: !item.plan.isFree && item.isPurchasable
            case .free: item.plan.isFree
            }
        }
        let rank: [Verdict] = [.covers, .coversWithExtra, .trialNeeded, .missingData, .falls, .missingFeature, .priceUnknown]
        return inScope.sorted { a, b in
            switch order {
            case .fit: (rank.firstIndex(of: a.verdict) ?? 9, -a.fit, a.plan.name) < (rank.firstIndex(of: b.verdict) ?? 9, -b.fit, b.plan.name)
            case .price: (a.proposedMonthly ?? .greatestFiniteMagnitude) < (b.proposedMonthly ?? .greatestFiniteMagnitude)
            case .saving: (a.savings?.monthly ?? -.greatestFiniteMagnitude) > (b.savings?.monthly ?? -.greatestFiniteMagnitude)
            case .use: (a.utilisation ?? .infinity) < (b.utilisation ?? .infinity)
            }
        }
    }

    private func compare(_ dashboard: Dashboard, _ width: CGFloat) -> some View {
        let side: CGFloat = (width >= 1_000 ? 400 : 300) + 2 * Gap.l, table = width - side - Gap.l
        let columns: Set<Column> = table >= 540 ? [.price, .saving, .use] : table >= 460 ? [.price, .saving] : [.price]
        // With no plan chosen, the first one for today's workload stays open while the slider moves.
        let rows = rows(dashboard, scale: model.scale), chosen = model.catalog.plan(model.selectedPlanID)?.id ?? self.rows(dashboard, scale: 1).first?.id
        let selected = rows.first { $0.id == chosen } ?? model.evaluation(chosen) ?? rows.first
        return VStack(alignment: .leading, spacing: Gap.l) {
            HStack(alignment: .bottom, spacing: Gap.l) {
                SegmentBar(options: [(Scope.budget, "Within \(INRFormat.string(model.preferences.budget))"), (.paid, "All paid"), (.free, "Free")], selection: $scope)
                Spacer(minLength: 0)
                Room(width: side) { WorkloadControl() }
            }
            HStack(alignment: .top, spacing: Gap.l) {
                VStack(spacing: 0) {
                    header(columns)
                    if rows.isEmpty { EmptyNote(symbol: "line.3.horizontal.decrease", title: "No plan fits this filter", text: "Try All paid, or raise the budget in Settings.") }
                    ForEach(rows) { row in
                        Hairline()
                        // On top of its space for the same reason as `Room`.
                        Color.clear.frame(height: PlanRow.height).overlay { PlanRow(item: row, isSelected: selected?.id == row.id, columns: columns).equatable() }
                    }
                }
                .frame(maxWidth: .infinity).animation(.settle, value: rows.map(\.id))
                Room(width: side) {
                    ZStack(alignment: .topLeading) {
                        if let selected {
                            PlanDetail(evaluation: selected, dashboard: dashboard).id(selected.id)
                                .transition(.opacity.combined(with: .offset(x: 10))).frame(width: side - 2 * Gap.l, alignment: .topLeading).panel()
                        }
                    }
                    .animation(.settle, value: selected?.id)
                }
            }
            .animation(.settle, value: selected?.id).animation(.settle, value: order).animation(.settle, value: scope)
        }
    }

    private func header(_ columns: Set<Column>) -> some View {
        HStack(spacing: Gap.s) {
            column("Plan", .fit).frame(maxWidth: .infinity, alignment: .leading)
            column("A month", .price).frame(width: PlanRow.width(.price), alignment: .trailing)
            if columns.contains(.saving) { column("You save", .saving).frame(width: PlanRow.width(.saving), alignment: .trailing) }
            if columns.contains(.use) { column("Limit use", .use).frame(width: PlanRow.width(.use), alignment: .trailing) }
        }
        .padding(.horizontal, Gap.m).padding(.bottom, Gap.s)
    }
    private func column(_ title: String, _ value: Column) -> some View {
        Button { order = value } label: {
            HStack(spacing: 3) { Text(title); if order == value { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) } }
                .font(.system(size: 11, weight: order == value ? .semibold : .regular)).foregroundStyle(order == value ? Ink.text : Ink.secondary)
        }
        .buttonStyle(.bare).help("Sort by \(title.lowercased())").accessibilityValue(order == value ? "Sorted" : "")
    }
}

private struct PlanRow: View, Equatable {
    static let height: CGFloat = 53
    static func width(_ column: AlternativesView.Column) -> CGFloat { column == .use ? 104 : 86 }
    @Environment(AppModel.self) private var model
    let item: PlanEvaluation
    let isSelected: Bool
    /// What fits beside the name. The detail panel always shows everything.
    let columns: Set<AlternativesView.Column>
    @State private var isOver = false
    private var verdict: String {
        guard item.verdict == .missingFeature, let first = item.missingMandatory.first else { return item.verdict.title }
        return "Missing \(first.title)" + (item.missingMandatory.count > 1 ? " and \(item.missingMandatory.count - 1) more" : "")
    }
    var body: some View {
        Button { model.selectedPlanID = item.id } label: {
            HStack(spacing: Gap.s) {
                HStack(spacing: Gap.m) {
                    ProviderMark(provider: model.descriptor(item.plan.provider), size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.plan.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1)
                            if item.isCurrent, columns.count > 1 { Text("You have this").font(.small).foregroundStyle(Ink.secondary) }
                        }
                        HStack(spacing: 4) {
                            Image(systemName: item.verdict.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(item.verdict.color)
                            Text(verdict).font(.note).foregroundStyle(Ink.secondary).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(item.cost.map { INRFormat.string($0.total) } ?? "–").font(.figure(13.5)).foregroundStyle(Ink.text)
                    if let extra = item.extraMonthly, extra > 0 { Text("+ \(INRFormat.string(extra))").font(.figure(11, .medium)).foregroundStyle(Ink.amber) }
                }
                .frame(width: Self.width(.price), alignment: .trailing)
                if columns.contains(.saving) { saving.frame(width: Self.width(.saving), alignment: .trailing) }
                if columns.contains(.use) { VStack(alignment: .trailing, spacing: 4) {
                    Text(use).font(.figure(12, .medium)).foregroundStyle(item.utilisation == nil ? Ink.tertiary : Ink.text)
                    Meter(share: item.utilisation, color: item.utilisation.map { levelColor($0, base: Ink.blue) } ?? Ink.blue, height: 4).frame(width: 84)
                }
                .frame(width: Self.width(.use), alignment: .trailing) }
            }
            .padding(.horizontal, Gap.m).frame(height: Self.height)
            .background(isSelected ? Ink.blue.opacity(0.13) : Ink.text.opacity(isOver ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare).onHover { isOver = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    private var use: String { item.utilisation.map { (item.isPartial ? "≥ " : "") + "\(Int(($0 * 100).rounded()))%" } ?? "Unknown" }
    /// Only what shows counts, so a step of the workload slider redraws just the rows it changes.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        let (x, y) = (a.item, b.item)
        return a.isSelected == b.isSelected && a.columns == b.columns && x.id == y.id && x.plan.name == y.plan.name && x.isCurrent == y.isCurrent
            && x.verdict == y.verdict && x.missingMandatory == y.missingMandatory && x.isPartial == y.isPartial && x.cost?.total == y.cost?.total
            && x.extraMonthly == y.extraMonthly && x.savings?.monthly == y.savings?.monthly && x.utilisation.map { ($0 * 100).rounded() } == y.utilisation.map { ($0 * 100).rounded() }
    }
    @ViewBuilder private var saving: some View {
        if let saving = item.savings?.monthly {
            Text(saving >= 0 ? INRFormat.string(saving) : "+ " + INRFormat.string(-saving)).font(.figure(13.5, .medium))
                .foregroundStyle(saving > 0 ? (item.verdict.isProven ? Ink.mint : Ink.secondary) : saving < 0 ? Ink.amber : Ink.secondary)
                .help(saving < 0 ? "Costs more than you pay now" : item.verdict.isProven ? "Saved each month" : "Saved only if this plan turns out to be enough")
        } else { Text("–").foregroundStyle(Ink.tertiary) }
    }
}

/// Every number a switching decision rests on.
struct PlanFigures: View {
    var evaluation: PlanEvaluation
    var columns = 2
    private var items: [(String, String, Color)] {
        let saving = evaluation.savings
        let extra: String = evaluation.extraMonthly.map { $0 > 0 ? INRFormat.string($0) : "None expected" } ?? "Unknown"
        let coverage: String = evaluation.coverage.map { "\(Int(($0 * 100).rounded()))%" } ?? (evaluation.isPartial ? "Only partly known" : "Unknown")
        let suffix = evaluation.extraMonthly == nil && !evaluation.verdict.isProven ? ", at most" : ""
        return [
            ("You pay now", INRFormat.string(evaluation.currentMonthly), Ink.text),
            ("You'd pay", evaluation.proposedMonthly.map { INRFormat.string($0) } ?? "Unknown", Ink.text),
            ("Saved a month", saving.map { INRFormat.string($0.monthly) + ($0.monthly > 0 ? suffix : "") } ?? "Unknown", (saving?.monthly ?? 0) > 0 ? Ink.mint : Ink.text),
            ("Saved a year", saving.map { INRFormat.string($0.annual) + ($0.annual > 0 ? suffix : "") } ?? "Unknown", (saving?.monthly ?? 0) > 0 ? Ink.mint : Ink.text),
            ("Extra charges", extra, (evaluation.extraMonthly ?? 0) > 0 ? Ink.amber : Ink.text),
            ("Workload covered", coverage, Ink.text),
            ("Risk of hitting limits", evaluation.risk.title, evaluation.risk == .high || evaluation.risk == .exceeded ? evaluation.risk.color : Ink.text),
            ("Confidence", evaluation.confidence.title, Ink.text),
        ]
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Gap.l, alignment: .topLeading), count: columns), alignment: .leading, spacing: Gap.m) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.0).font(.small).foregroundStyle(Ink.secondary)
                    Text(item.1).font(.figure(16)).foregroundStyle(item.2).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
        }
    }
}

private struct PlanDetail: View {
    @Environment(AppModel.self) private var model
    var evaluation: PlanEvaluation
    var dashboard: Dashboard
    var body: some View {
        let provider = model.descriptor(evaluation.plan.provider)
        VStack(alignment: .leading, spacing: Gap.l) {
            HStack(spacing: Gap.m) {
                ProviderMark(provider: provider, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(evaluation.plan.name).font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text)
                    Text(evaluation.isCurrent ? "\(provider.product), you have this" : provider.product).font(.note).foregroundStyle(Ink.secondary)
                }
                Spacer(minLength: 0)
            }
            Tag(text: evaluation.verdict.title, symbol: evaluation.verdict.symbol, color: evaluation.verdict.color)
            PlanFigures(evaluation: evaluation)
            Hairline()
            ReplayChart(replay: dashboard.evaluator.replay(evaluation.plan, scale: model.scale))
            Hairline()
            CapabilityChanges(evaluation: evaluation)
            if !evaluation.verdict.isProven && evaluation.verdict != .missingFeature { TrialGuide { dashboard.evaluator.trial(for: evaluation) } }
            Hairline()
            EvidenceView(evaluation: evaluation, showsTitle: false)
            CheckoutPrice(plan: evaluation.plan)
            if let url = provider.pricingURL { Link("Open \(provider.name)'s pricing page", destination: url).buttonStyle(QuietButtonStyle(tint: Ink.blue)) }
        }
    }
}

/// The person's own last 30 days, run through a plan's published limits.
struct ReplayChart: View {
    var replay: Replay
    @State private var focus: Int?
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            Text("Your last 30 days on this plan").font(.rowTitle).foregroundStyle(Ink.text)
            Text(caption).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            if let peak = replay.days.compactMap(\.level).max() {
                let top = ReplayPlot.top(for: peak)
                Drawing(animation: .spring(duration: 0.9, bounce: 0.08)) { drawn in
                    ReplayPlot(replay: replay, focus: focus, top: top, drawn: drawn)
                        .animation(still ? nil : .settle, value: top)
                        .onPointer { point, size in focus = point.flatMap { ReplayPlot.index(at: $0.x, in: size.width, of: replay.days.count) } }
                        .frame(height: 130)
                }
            }
        }
    }
    private var caption: String {
        guard let focus, replay.days.indices.contains(focus) else { return replay.summary }
        let day = LocalClock.india.format(replay.days[focus].date, "d MMM")
        guard let level = replay.days[focus].level else { return "\(day): not tracked" }
        return "\(day): \(ReplayPlot.percent(level)) \(replay.isCumulative ? "of the month's allowance used so far" : "of the tightest limit")"
    }
}

/// Drawn in one go, because it follows the workload slider. Its scale grows in steps, so the line moves and not the axis.
private struct ReplayPlot: View, Animatable {
    var replay: Replay
    var focus: Int?
    var top: Double
    var drawn: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(top, drawn) }
        set { top = newValue.first; drawn = newValue.second }
    }
    private static let gutter: CGFloat = 40, head: CGFloat = 8, foot: CGFloat = 20

    static func top(for peak: Double) -> Double { [1.25, 1.7, 2.3, 3.2, 4.6, 7, 12, 25].first { peak <= $0 * 0.96 } ?? peak * 1.1 }
    static func index(at x: CGFloat, in width: CGFloat, of count: Int) -> Int? {
        guard count > 0, width > gutter else { return nil }
        return min(count - 1, max(0, Int((x - gutter) / (width - gutter) * CGFloat(count))))
    }
    static func percent(_ level: Double) -> String { "\(Int((level * 100).rounded()))%" }

    var body: some View {
        Canvas { context, size in draw(&context, size) }
            .accessibilityElement().accessibilityAddTraits(.isImage).accessibilityLabel("Your last 30 days on this plan").accessibilityValue(replay.summary).accessibilityChartDescriptor(self)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let plot = CGRect(x: Self.gutter, y: Self.head, width: size.width - Self.gutter, height: size.height - Self.head - Self.foot)
        let days = replay.days, slot = plot.width / CGFloat(max(1, days.count))
        func x(_ index: Int) -> CGFloat { plot.minX + (CGFloat(index) + 0.5) * slot }
        func y(_ level: Double) -> CGFloat { plot.maxY - plot.height * CGFloat(level / top) }
        func rule(_ from: CGPoint, _ to: CGPoint) -> Path { Path { $0.move(to: from); $0.addLine(to: to) } }

        let step = [0.5, 1, 2, 5, 10, 20].first { top / $0 <= 3.5 } ?? 50
        for level in stride(from: 0, through: top, by: step) {
            context.stroke(rule(CGPoint(x: plot.minX, y: y(level)), CGPoint(x: plot.maxX, y: y(level))), with: .color(Ink.hairline), lineWidth: 1)
            context.draw(Text(Self.percent(level)).font(.small).foregroundStyle(Ink.tertiary), at: CGPoint(x: plot.minX - 6, y: y(level)), anchor: .trailing)
        }
        for index in stride(from: 3, to: days.count, by: 8) {
            context.draw(Text(LocalClock.india.format(days[index].date, "d MMM")).font(.small).foregroundStyle(Ink.tertiary), at: CGPoint(x: x(index), y: size.height), anchor: .bottom)
        }
        if let focus, days.indices.contains(focus) {
            context.stroke(rule(CGPoint(x: x(focus), y: plot.minY), CGPoint(x: x(focus), y: plot.maxY)), with: .color(Ink.tertiary), lineWidth: 1)
        }

        let known = days.indices.compactMap { index in days[index].level.map { (index: index, level: $0 * drawn) } }
        if replay.isCumulative, let first = known.first, let last = known.last {
            let line = Path { $0.addLines(known.map { CGPoint(x: x($0.index), y: y($0.level)) }) }
            var area = line
            area.addLine(to: CGPoint(x: x(last.index), y: plot.maxY)); area.addLine(to: CGPoint(x: x(first.index), y: plot.maxY)); area.closeSubpath()
            context.fill(area, with: .color(Ink.blue.opacity(0.14)))
            context.stroke(line, with: .color(Ink.blue), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            let marked = known.first { $0.index == focus } ?? last
            let spot = CGRect(x: x(marked.index) - 4, y: y(marked.level) - 4, width: 8, height: 8)
            context.fill(Path(ellipseIn: spot.insetBy(dx: -2, dy: -2)), with: .color(Ink.surface))
            context.fill(Path(ellipseIn: spot), with: .color(Ink.blue))
        } else {
            for day in known {
                let bar = CGRect(x: x(day.index) - slot * 0.28, y: y(day.level), width: slot * 0.56, height: max(0, plot.maxY - y(day.level)))
                let corner = min(3, bar.height, bar.width / 2)
                context.fill(Path(roundedRect: bar, cornerRadii: RectangleCornerRadii(topLeading: corner, topTrailing: corner)), with: .color(levelColor(days[day.index].level ?? 0, base: Ink.blue)))
            }
        }

        context.stroke(rule(CGPoint(x: plot.minX, y: y(1)), CGPoint(x: plot.maxX, y: y(1))), with: .color(Ink.text.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        // Credits add up towards the right, so the left is free.
        let side: CGFloat = replay.isCumulative ? plot.minX + 4 : plot.maxX
        context.draw(Text("Plan limit").font(.small).foregroundStyle(Ink.secondary), at: CGPoint(x: side, y: y(1) - 3), anchor: replay.isCumulative ? .bottomLeading : .bottomTrailing)
    }
}

extension ReplayPlot: AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        let known = replay.days.compactMap { day in day.level.map { (name: LocalClock.india.format(day.date, "d MMM"), level: $0) } }
        return AXChartDescriptor(
            title: "Your last 30 days on this plan", summary: replay.summary,
            xAxis: AXCategoricalDataAxisDescriptor(title: "Day", categoryOrder: known.map(\.name)),
            yAxis: AXNumericDataAxisDescriptor(title: "Used", range: 0...max(1, known.map(\.level).max() ?? 1), gridlinePositions: [1]) { Self.percent($0) },
            additionalAxes: [], series: [AXDataSeriesDescriptor(name: "Used", isContinuous: replay.isCumulative, dataPoints: known.map { AXDataPoint(x: $0.name, y: $0.level) })]
        )
    }
}

struct TrialGuide: View {
    /// Written only when someone opens it.
    var steps: () -> [TrialStep]
    @State private var isOpen = false
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            Button { withAnimation(.settle) { isOpen.toggle() } } label: {
                HStack { Label("How to test it in a week", systemImage: "flask").font(.rowTitle).foregroundStyle(Ink.text); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)) }.contentShape(Rectangle())
            }
            .buttonStyle(.bare)
            if isOpen {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(steps()) { step in
                        HStack(alignment: .top, spacing: Gap.s) {
                            Text("\(step.id)").font(.figure(11)).foregroundStyle(Ink.text).frame(width: 18, height: 18).background(Ink.text.opacity(0.08), in: Circle())
                            Text(step.text).font(.note).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .padding(Gap.m).background(Ink.text.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Published prices often differ from what an Indian card is charged, so the amount seen at checkout wins.
private struct CheckoutPrice: View {
    @Environment(AppModel.self) private var model
    var plan: Plan
    @State private var isEditing = false
    @State private var amount: Decimal?
    @State private var currency: Currency = .inr
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.s) {
            if let price = plan.checkoutPrice {
                HStack {
                    Text("Using the \(price.money.formatted) you saw at checkout").font(.note).foregroundStyle(Ink.text)
                    Spacer()
                    Button("Use list price") { model.setCheckoutPrice(nil, for: plan.id) }.buttonStyle(QuietButtonStyle())
                }
            } else if isEditing {
                HStack(alignment: .bottom, spacing: Gap.s) {
                    NumberField("Total a month, with tax", value: $amount, prefix: currency.symbol, width: 130)
                    SegmentBar(options: Currency.allCases.map { ($0, $0.symbol) }, selection: $currency).padding(.bottom, 2)
                    Spacer(minLength: 0)
                    Button("Use") { if let amount { model.setCheckoutPrice(ListPrice(Money(amount, currency), tax: .inclusive), for: plan.id) }; isEditing = false }.buttonStyle(QuietButtonStyle(tint: Ink.blue)).disabled((amount ?? 0) <= 0).padding(.bottom, 2)
                }
            } else {
                Button("I see a different price at checkout") { withAnimation(.settle) { isEditing = true } }.buttonStyle(QuietButtonStyle())
            }
        }
    }
}

// MARK: Features

/// What each plan can do, next to what the person says they can't work without.
private struct FeatureMatrix: View {
    @Environment(AppModel.self) private var model
    @Environment(\.contentWidth) private var width
    var dashboard: Dashboard
    @State private var hint: String?

    private var candidates: [PlanEvaluation] {
        let list = dashboard.report.evaluations.filter { !$0.plan.isFree && $0.isPurchasable && $0.cost != nil && $0.fits(model.preferences.budget) }.sorted { $0.fit > $1.fit }
        var seen = Set<ProviderID>(), picks: [PlanEvaluation] = []
        // One column per provider keeps the table readable and the comparison broad.
        for item in list where seen.insert(item.plan.provider).inserted { picks.append(item) }
        if let chosen = model.selectedEvaluation, !picks.contains(where: { $0.id == chosen.id }) { picks.removeAll { $0.plan.provider == chosen.plan.provider }; picks.insert(chosen, at: 0) }
        return Array(picks.prefix(width >= 1_000 ? 6 : width >= 840 ? 4 : 3))
    }
    private func now(_ capability: Capability) -> CapabilityFact {
        let facts = model.subscriptions.filter(\.isActive).compactMap { model.catalog.plan($0.planID)?.fact(capability) }
        return facts.first { $0.level == .yes } ?? facts.first { $0.level == .limited } ?? (facts.contains { $0.level == .unverified } || facts.isEmpty ? CapabilityFact(.unverified) : CapabilityFact(.no))
    }

    var body: some View {
        let candidates = candidates
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("What each plan can do", hint ?? "Point at a mark for the detail. Must-haves rule out any plan without them.") { legend }
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow(alignment: .bottom) {
                    Text("Feature").font(.small).foregroundStyle(Ink.secondary)
                    Text("You need it").font(.small).foregroundStyle(Ink.secondary)
                    Text("Today").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).frame(maxWidth: .infinity)
                    ForEach(candidates) { item in
                        VStack(spacing: 2) {
                            Text(item.plan.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.text).multilineTextAlignment(.center)
                            Text(item.cost.map { INRFormat.string($0.total) } ?? "–").font(.figure(11, .medium)).foregroundStyle(Ink.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, Gap.s)
                ForEach(Capability.allCases) { capability in
                    Hairline().gridCellUnsizedAxes(.horizontal)
                    GridRow(alignment: .center) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(capability.title).font(.rowTitle).foregroundStyle(Ink.text)
                            Text(capability.relevance).font(.small).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.trailing, Gap.m).frame(width: width >= 1_000 ? 262 : 212, alignment: .leading)
                        RequirementPicker(capability: capability).frame(width: 120, alignment: .leading)
                        mark(now(capability), "Today", capability)
                        ForEach(candidates) { mark($0.plan.fact(capability), $0.plan.name, capability) }
                    }
                    .padding(.vertical, 7)
                }
            }
            .panel()
        }
    }

    private func mark(_ fact: CapabilityFact, _ plan: String, _ capability: Capability) -> some View {
        let (symbol, color, word): (String, Color, String) = switch fact.level {
        case .yes: ("checkmark", Ink.text, "Yes")
        case .limited: ("circle.lefthalf.filled", Ink.secondary, "Limited")
        case .no: ("minus", Ink.tertiary, "No")
        case .unverified: ("questionmark", Ink.tertiary, "Not confirmed")
        }
        return Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 26).contentShape(Rectangle())
            .onHover { hint = $0 ? "\(plan), \(capability.title.lowercased()): \(fact.note ?? word.lowercased())" : nil }
            .accessibilityLabel("\(plan): \(word)")
    }
    private var legend: some View {
        HStack(spacing: Gap.m) {
            ForEach([("checkmark", "Yes"), ("circle.lefthalf.filled", "Limited"), ("minus", "No"), ("questionmark", "Not confirmed")], id: \.1) { item in
                HStack(spacing: 4) { Image(systemName: item.0).font(.system(size: 9, weight: .semibold)); Text(item.1) }.font(.small).foregroundStyle(Ink.secondary)
            }
        }
    }
}

struct RequirementPicker: View {
    @Environment(AppModel.self) private var model
    var capability: Capability
    var body: some View {
        Picker(capability.title, selection: Binding(get: { model.preferences.requirements[capability] ?? .optional }, set: { value in model.edit { $0.requirements[capability] = value } })) {
            Text("Must have").tag(Requirement.mandatory); Text("Nice to have").tag(Requirement.optional); Text("Ignore").tag(Requirement.ignored)
        }
        .labelsHidden().controlSize(.small)
    }
}

// MARK: Advice

private struct Advice: View {
    @Environment(AppModel.self) private var model
    @Environment(\.contentWidth) private var width
    var dashboard: Dashboard
    @State private var open: String?
    var body: some View {
        let report = model.scale == 1 ? dashboard.report : dashboard.evaluator.report(scale: model.scale)
        HStack(alignment: .top, spacing: Gap.xl) {
            VStack(alignment: .leading, spacing: Gap.m) {
                ForEach(report.recommendations) { item in
                    VStack(alignment: .leading, spacing: 0) {
                        RecommendationRow(item: item) { withAnimation(.settle) { open = open == item.id ? nil : item.id } }
                        if open == item.id, let evaluation = report.evaluation(item.planID) {
                            VStack(alignment: .leading, spacing: Gap.l) {
                                PlanFigures(evaluation: evaluation, columns: width >= 1_000 ? 4 : 2)
                                CapabilityChanges(evaluation: evaluation)
                                if let extra = report.evaluation(item.addOnID) { Text("Free add-on: \(extra.plan.name). \(extra.plan.allowanceNote)").font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
                                EvidenceView(evaluation: evaluation, showsTitle: false)
                                if !evaluation.verdict.isProven { TrialGuide { dashboard.evaluator.trial(for: evaluation) } }
                            }
                            .padding(.leading, 32).padding(.bottom, Gap.m).transition(.opacity.combined(with: .offset(y: -6)))
                        }
                    }
                    Hairline()
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            if !report.gaps.isEmpty { MissingEvidence(gaps: report.gaps).frame(width: min(340, width * 0.36)) }
        }
        .onAppear { open = open ?? report.recommendations.first { $0.planID != nil }?.id }
    }
}
