import AgentROICore
import Charts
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

    private func rows(_ dashboard: Dashboard) -> [PlanEvaluation] {
        let all = model.scale == 1 ? dashboard.report.evaluations : dashboard.evaluator.all(scale: model.scale)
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
        let detail: CGFloat = width >= 1_000 ? 400 : 300, table = width - detail - 3 * Gap.l
        let columns: Set<Column> = table >= 540 ? [.price, .saving, .use] : table >= 460 ? [.price, .saving] : [.price]
        let rows = rows(dashboard), selected = rows.first { $0.id == model.selectedPlanID } ?? model.selectedEvaluation ?? rows.first
        return VStack(alignment: .leading, spacing: Gap.l) {
            HStack(alignment: .bottom, spacing: Gap.l) {
                SegmentBar(options: [(Scope.budget, "Within \(INRFormat.string(model.preferences.budget))"), (.paid, "All paid"), (.free, "Free")], selection: $scope)
                Spacer(minLength: 0)
                WorkloadControl().frame(width: detail + 2 * Gap.l)
            }
            HStack(alignment: .top, spacing: Gap.l) {
                VStack(spacing: 0) {
                    header(columns)
                    if rows.isEmpty { EmptyNote(symbol: "line.3.horizontal.decrease", title: "No plan fits this filter", text: "Try All paid, or raise the budget in Settings.") }
                    ForEach(rows) { row in
                        Hairline()
                        PlanRow(item: row, isSelected: selected?.id == row.id, columns: columns)
                    }
                }
                .frame(maxWidth: .infinity)
                if let selected {
                    PlanDetail(evaluation: selected, dashboard: dashboard).id(selected.id)
                        .transition(.opacity.combined(with: .offset(x: 10))).frame(width: detail, alignment: .topLeading).panel()
                }
            }
            .animation(.settle, value: selected?.id).animation(.settle, value: order).animation(.settle, value: scope)
        }
    }

    private func header(_ columns: Set<Column>) -> some View {
        HStack(spacing: Gap.s) {
            column("Plan", .fit).frame(maxWidth: .infinity, alignment: .leading)
            column("A month", .price).frame(width: 86, alignment: .trailing)
            if columns.contains(.saving) { column("You save", .saving).frame(width: 86, alignment: .trailing) }
            if columns.contains(.use) { column("Limit use", .use).frame(width: 104, alignment: .trailing) }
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

private struct PlanRow: View {
    @Environment(AppModel.self) private var model
    var item: PlanEvaluation
    var isSelected: Bool
    /// What fits beside the name. The detail panel always shows everything.
    var columns: Set<AlternativesView.Column>
    @State private var isOver = false
    private var verdict: String {
        guard item.verdict == .missingFeature, let first = item.missingMandatory.first else { return item.verdict.title }
        return "Missing \(first.title)" + (item.missingMandatory.count > 1 ? " and \(item.missingMandatory.count - 1) more" : "")
    }
    var body: some View {
        Button { withAnimation(.merge) { model.selectedPlanID = item.id } } label: {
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
                .frame(width: 86, alignment: .trailing)
                if columns.contains(.saving) { saving.frame(width: 86, alignment: .trailing) }
                if columns.contains(.use) { VStack(alignment: .trailing, spacing: 4) {
                    Text(use).font(.figure(12, .medium)).foregroundStyle(item.utilisation == nil ? Ink.tertiary : Ink.text)
                    Meter(share: item.utilisation, color: item.utilisation.map { levelColor($0, base: Ink.blue) } ?? Ink.blue, height: 4).frame(width: 84)
                }
                .frame(width: 104, alignment: .trailing) }
            }
            .padding(.horizontal, Gap.m).padding(.vertical, 10)
            .background(isSelected ? Ink.blue.opacity(0.13) : Ink.text.opacity(isOver ? 0.04 : 0), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare).onHover { isOver = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    private var use: String { item.utilisation.map { (item.isPartial ? "≥ " : "") + "\(Int(($0 * 100).rounded()))%" } ?? "Unknown" }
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
            if !evaluation.verdict.isProven && evaluation.verdict != .missingFeature { TrialGuide(steps: dashboard.evaluator.trial(for: evaluation)) }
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
    @State private var hovered: Date?
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let known = replay.days.filter { $0.level != nil }, top = max(1.15, (known.compactMap(\.level).max() ?? 1) * 1.08)
        VStack(alignment: .leading, spacing: Gap.s) {
            Text("Your last 30 days on this plan").font(.rowTitle).foregroundStyle(Ink.text)
            Text(caption).font(.note).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            if !known.isEmpty {
                Chart {
                    ForEach(known) { day in
                        if replay.isCumulative {
                            AreaMark(x: .value("Day", day.date), y: .value("Used", (day.level ?? 0) * drawn)).foregroundStyle(Ink.blue.opacity(0.14))
                            LineMark(x: .value("Day", day.date), y: .value("Used", (day.level ?? 0) * drawn)).foregroundStyle(Ink.blue).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        } else {
                            BarMark(x: .value("Day", day.date, unit: .day, calendar: LocalClock.india.calendar), y: .value("Used", (day.level ?? 0) * drawn), width: .ratio(0.55)).foregroundStyle(levelColor(day.level ?? 0, base: Ink.blue)).cornerRadius(3)
                        }
                    }
                    RuleMark(y: .value("Limit", 1)).foregroundStyle(Ink.text.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) { Text("Plan limit").font(.small).foregroundStyle(Ink.secondary) }
                    if let day = focus { RuleMark(x: .value("Day", day.date)).foregroundStyle(Ink.hairline) }
                }
                .chartYScale(domain: 0...top).chartXScale(domain: (replay.days.first?.date ?? Date())...(replay.days.last?.date ?? Date()))
                .chartXSelection(value: $hovered)
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in AxisGridLine().foregroundStyle(Ink.hairline); AxisValueLabel { if let level = value.as(Double.self) { Text("\(Int((level * 100).rounded()))%").font(.small).foregroundStyle(Ink.tertiary) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { value in AxisValueLabel { if let date = value.as(Date.self) { Text(LocalClock.india.format(date, "d MMM")).font(.small).foregroundStyle(Ink.tertiary) } } } }
                .frame(height: 130)
                .onAppear { withAnimation(still ? nil : .spring(duration: 0.9, bounce: 0.08)) { drawn = 1 } }
            }
        }
    }
    private var focus: ReplayDay? { hovered.flatMap { date in replay.days.first { LocalClock.india.dayIndex($0.date) == LocalClock.india.dayIndex(date) } } }
    private var caption: String {
        guard let focus else { return replay.summary }
        let day = LocalClock.india.format(focus.date, "d MMM")
        guard let level = focus.level else { return "\(day): not tracked" }
        return "\(day): \(Int((level * 100).rounded()))% \(replay.isCumulative ? "of the month's allowance used so far" : "of the tightest limit")"
    }
}

struct TrialGuide: View {
    var steps: [TrialStep]
    @State private var isOpen = false
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            Button { withAnimation(.settle) { isOpen.toggle() } } label: {
                HStack { Label("How to test it in a week", systemImage: "flask").font(.rowTitle).foregroundStyle(Ink.text); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)) }.contentShape(Rectangle())
            }
            .buttonStyle(.bare)
            if isOpen {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(steps) { step in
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
                                if !evaluation.verdict.isProven { TrialGuide(steps: dashboard.evaluator.trial(for: evaluation)) }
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
