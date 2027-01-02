import AgentROICore
import Charts
import SwiftUI

struct UsageView: View {
    @Environment(AppModel.self) private var model
    @State private var provider: ProviderID?
    @State private var span = 30
    @State private var measure = Measure.all

    enum Measure: Hashable {
        case all, fresh
        func value(_ tokens: TokenCounts) -> Int { self == .all ? tokens.total : tokens.fresh }
    }

    var body: some View {
        ScreenScaffold("Usage", subtitle: "Counted from your own records. Days nobody measured are left blank.") {
            SegmentBar(options: [(7, "7 days"), (30, "30 days"), (90, "90 days")], selection: $span)
        } content: {
            if let dashboard = model.dashboard, !dashboard.usage.isEmpty {
                let usage = provider.flatMap { dashboard.byProvider[$0] } ?? dashboard.usage
                if dashboard.byProvider.count > 1 { filters(dashboard) }
                DailySection(usage: usage, span: span, measure: $measure, color: provider.map { model.descriptor($0).color } ?? Ink.blue, totalsOnly: provider == .openAI)
                Fitted { width in
                    HStack(alignment: .top, spacing: Gap.l) {
                        ModelSection(usage: usage).frame(maxWidth: .infinity, alignment: .topLeading).panel()
                        TokenTypes(tokens: usage.month, totalsOnly: provider == .openAI).frame(width: min(340, width * 0.33), alignment: .topLeading).panel()
                    }
                }
                HeatmapSection(usage: usage, measure: measure)
                Fitted { width in
                    HStack(alignment: .top, spacing: Gap.xl) {
                        HourGrid(usage: usage).frame(maxWidth: .infinity, alignment: .topLeading)
                        PeakSection(usage: usage, profile: dashboard.evaluator.profile).frame(width: min(380, width * 0.38), alignment: .topLeading)
                    }
                }
                LimitHistory()
                ValueSection(dashboard: dashboard)
            } else {
                EmptyNote(symbol: "chart.bar.xaxis", title: "No usage recorded yet", text: "Turn on Claude Code tracking, connect Copilot, or import a Cursor CSV. Nothing is estimated until there is something to measure.", action: ("Open connections", { model.screen = .settings }))
            }
        }
    }

    private func filters(_ dashboard: Dashboard) -> some View {
        let ids = dashboard.byProvider.keys.sorted { (dashboard.byProvider[$0]?.month.total ?? 0) > (dashboard.byProvider[$1]?.month.total ?? 0) }
        return SegmentBar(options: [(ProviderID?.none, "Everything")] + ids.map { (ProviderID?.some($0), model.descriptor($0).name) }, selection: $provider)
    }
}

/// Totals, and a chart you can scrub. The figures above it follow the pointer.
private struct DailySection: View {
    var usage: UsageAnalytics
    var span: Int
    @Binding var measure: UsageView.Measure
    var color: Color
    var totalsOnly: Bool
    @State private var hovered: Date?
    @State private var drawn = 0.0
    @State private var showsTable = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var days: [UsageAnalytics.Day] { Array(usage.days.suffix(span)) }
    private var focus: UsageAnalytics.Day? { hovered.flatMap { date in days.first { $0.index == LocalClock.india.dayIndex(date) } } }

    var body: some View {
        let shown = focus.map { [$0] } ?? days, tokens = shown.reduce(TokenCounts()) { $0 + $1.tokens }
        VStack(alignment: .leading, spacing: Gap.l) {
            HStack(alignment: .top, spacing: Gap.l) {
                Stat(label: focus.map { LocalClock.india.format($0.date, "EEEE d MMMM") } ?? period,
                     value: TokenFormat.string(measure.value(tokens)), note: measure == .all ? "tokens, including cache reads" : "tokens, without cache reads", size: 34)
                Stat(label: "Sessions", value: sessions(shown), size: 34)
                Stat(label: focus == nil ? "Active days" : "Requests", value: focus.map { "\($0.requests)" } ?? "\(shown.filter(\.isActive).count)", size: 34)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) { Text("At API prices").font(.note).foregroundStyle(Ink.secondary); BasisTag(basis: .estimated) }
                    Text(apiValue(shown)).font(.figure(34)).foregroundStyle(Ink.text).contentTransition(.numericText())
                    if usage.apiEquivalent.unpricedTokens > 0 { Text("Some models have no published price and are left out").font(.small).foregroundStyle(Ink.tertiary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showsTable { table } else { chart }
            HStack {
                if !totalsOnly { SegmentBar(options: [(.all, "All tokens"), (.fresh, "Without cache reads")], selection: $measure) }
                Spacer()
                Button(showsTable ? "Show chart" : "Show table") { withAnimation(.settle) { showsTable.toggle() } }.buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var period: String { days.count >= span ? "Last \(span) days" : days.count == 1 ? "First day tracked" : "All \(days.count) days tracked" }

    private func sessions(_ days: [UsageAnalytics.Day]) -> String? {
        let count = days.reduce(0) { $0 + $1.sessions }
        return count == 0 && !usage.hasHours ? nil : "\(count)"
    }
    private func apiValue(_ days: [UsageAnalytics.Day]) -> String {
        let known = days.compactMap(\.apiUSD)
        return known.isEmpty ? "–" : USDFormat.string(known.reduce(0, +), fraction: known.reduce(0, +) < 100 ? 2 : 0)
    }

    private var chart: some View {
        Chart(days) { day in
            BarMark(x: .value("Day", day.date, unit: .day, calendar: LocalClock.india.calendar), y: .value("Tokens", Double(measure.value(day.tokens)) * drawn), width: .ratio(span > 60 ? 0.8 : 0.62))
                .foregroundStyle(color.gradient)
                .opacity(focus == nil || focus?.index == day.index ? 1 : 0.35)
                .cornerRadius(3)
        }
        .chartXSelection(value: $hovered)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 7)) { value in
                AxisValueLabel { if let date = value.as(Date.self) { Text(LocalClock.india.format(date, "d MMM")).font(.small).foregroundStyle(Ink.tertiary) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Ink.hairline)
                AxisValueLabel { if let amount = value.as(Double.self) { Text(TokenFormat.string(Int(amount))).font(.small).foregroundStyle(Ink.tertiary) } }
            }
        }
        .frame(height: 220)
        .onAppear { withAnimation(still ? nil : .spring(duration: 0.9, bounce: 0.1)) { drawn = 1 } }
        .animation(.settle, value: measure).animation(.settle, value: span)
    }

    private var table: some View {
        VStack(spacing: 0) {
            row("Day", "Input", "Cache writes", "Cache reads", "Output", "Sessions", header: true)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(days.reversed()) { day in
                        Hairline()
                        row(LocalClock.india.format(day.date, "EEE d MMM"), TokenFormat.string(day.tokens.input), TokenFormat.string(day.tokens.cacheWrite), TokenFormat.string(day.tokens.cacheRead), TokenFormat.string(day.tokens.output), "\(day.sessions)", header: false)
                    }
                }
            }
            .frame(height: 190)
        }
    }
    private func row(_ cells: String..., header: Bool) -> some View {
        HStack {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                Text(cell).font(header ? .small : .system(size: 12).monospacedDigit()).foregroundStyle(header ? Ink.secondary : Ink.text).frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct ModelSection: View {
    var usage: UsageAnalytics
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Models", "Share of tokens over 30 days")
            if usage.models.isEmpty { Text("This source reports totals only, without naming models.").font(.note).foregroundStyle(Ink.secondary) }
            ForEach(usage.models.prefix(6)) { model in
                VStack(spacing: 5) {
                    HStack {
                        Text(model.name).font(.rowTitle).foregroundStyle(Ink.text)
                        Spacer()
                        Text(TokenFormat.string(model.tokens.total)).font(.figure(12, .medium)).foregroundStyle(Ink.text)
                        Text(model.apiUSD.map { "≈ " + USDFormat.string($0, fraction: 2) } ?? "no price").font(.figure(12, .regular)).foregroundStyle(Ink.secondary).frame(width: 76, alignment: .trailing)
                    }
                    Meter(share: model.share)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct TokenTypes: View {
    var tokens: TokenCounts
    var totalsOnly: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Kinds of tokens", totalsOnly ? "Codex reports one daily total, with no breakdown" : "Cache reads are cheap repeats of earlier context")
            if !totalsOnly {
                row("Cache reads", tokens.cacheRead); row("Cache writes", tokens.cacheWrite); row("New input", tokens.input); row("Output", tokens.output)
            }
        }
    }
    private func row(_ name: String, _ count: Int) -> some View {
        VStack(spacing: 5) {
            HStack { Text(name).font(.rowTitle).foregroundStyle(Ink.text); Spacer(); Text(TokenFormat.string(count)).font(.figure(12, .medium)).foregroundStyle(Ink.text) }
            Meter(share: tokens.total == 0 ? 0 : Double(count) / Double(tokens.total))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Half a year at a glance. Dashed squares are days before tracking began.
private struct HeatmapSection: View {
    var usage: UsageAnalytics
    var measure: UsageView.Measure
    @State private var hovered: Heatmap.Cell?
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still
    private let cell: CGFloat = 15, gap: CGFloat = 4

    var body: some View {
        let map = Heatmap(days: usage.days, value: { measure.value($0.tokens) }, weeks: 52, now: Date())
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Active days", caption) { legend }
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .topLeading) {
                        ForEach(map.months) { label in Text(label.text).font(.small).foregroundStyle(Ink.tertiary).offset(x: CGFloat(label.column) * (cell + gap)) }
                    }
                    .frame(height: 14, alignment: .topLeading)
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(0..<map.columns, id: \.self) { column in
                            VStack(spacing: gap) { ForEach(map.cells.filter { $0.column == column }) { square($0) } }
                                .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 6)
                                .animation(still ? nil : .smooth(duration: 0.4).delay(Double(column) * 0.008), value: shown)
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
        }
        .onAppear { shown = true }
    }
    private var caption: String {
        guard let hovered else { return usage.currentStreak > 1 ? "\(usage.currentStreak) days in a row" : "A stronger colour means a busier day" }
        return "\(LocalClock.india.format(hovered.date, "EEEE d MMMM")): \(hovered.level == .unknown ? "not tracked" : hovered.value == 0 ? "no activity" : TokenFormat.string(hovered.value) + " tokens")"
    }
    private func square(_ day: Heatmap.Cell) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        return Group {
            switch day.level {
            case .unknown: shape.strokeBorder(Ink.hairline, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            case .none: shape.fill(Ink.text.opacity(0.06))
            case .step(let step): shape.fill(Ink.heat[min(Ink.heat.count, max(1, step)) - 1])
            }
        }
        .frame(width: cell, height: cell)
        .scaleEffect(hovered?.day == day.day ? 1.25 : 1).animation(.touch, value: hovered?.day == day.day)
        .onHover { if $0 { hovered = day } else if hovered?.day == day.day { hovered = nil } }
    }
    private var legend: some View {
        HStack(spacing: 4) {
            Text("Quiet").font(.small).foregroundStyle(Ink.tertiary)
            ForEach(0..<Ink.heat.count, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(Ink.heat[$0]).frame(width: 11, height: 11) }
            Text("Busy").font(.small).foregroundStyle(Ink.tertiary)
        }
        .accessibilityHidden(true)
    }
}

/// When in the week work happens, in India time.
private struct HourGrid: View {
    var usage: UsageAnalytics
    private let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    var body: some View {
        let top = max(1, usage.hours.flatMap { $0 }.max() ?? 1)
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Hours", "Last 30 days, without cache reads, India time")
            if usage.hasHours {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { day in
                        GridRow {
                            Text(names[day]).font(.small).foregroundStyle(Ink.tertiary).frame(width: 30, alignment: .leading)
                            ForEach(0..<24, id: \.self) { hour in
                                let value = usage.hours[day][hour]
                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(fill(Double(value) / Double(top))).frame(height: 18).frame(maxWidth: .infinity)
                                    .help("\(names[day]) \(hour):00, \(value == 0 ? "no activity" : TokenFormat.string(value) + " tokens")")
                            }
                        }
                    }
                    GridRow {
                        Text("").frame(width: 30)
                        ForEach(0..<24, id: \.self) { hour in Text(hour % 6 == 0 ? "\(hour)" : " ").font(.small).foregroundStyle(Ink.tertiary).fixedSize().frame(maxWidth: .infinity, alignment: .leading) }
                    }
                }
            } else { Text("This source reports days, not hours.").font(.note).foregroundStyle(Ink.secondary) }
        }
    }
    private func fill(_ share: Double) -> Color { share <= 0 ? Ink.text.opacity(0.06) : Ink.heat[min(4, Int((share.squareRoot() * 5).rounded(.down)))] }
}

private struct PeakSection: View {
    var usage: UsageAnalytics
    var profile: WorkloadProfile
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.m) {
            SectionHeader("Heaviest 5-hour stretches", "A new plan has to survive these")
            if usage.bursts.isEmpty { Text("Shown once a source reports individual requests.").font(.note).foregroundStyle(Ink.secondary) }
            ForEach(usage.bursts) { burst in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(LocalClock.india.format(burst.start, "EEE d MMM, h:mm a")).font(.rowTitle).foregroundStyle(Ink.text)
                        Text("\(Phrase.count(burst.requests, "request")), \(Phrase.count(burst.sessions, "session"))").font(.small).foregroundStyle(Ink.secondary)
                    }
                    Spacer()
                    Text(TokenFormat.string(burst.tokens.fresh)).font(.figure(14)).foregroundStyle(Ink.text)
                }
                .accessibilityElement(children: .combine)
            }
            if profile.peakConcurrentSessions > 1 { Text("At most \(profile.peakConcurrentSessions) sessions ran at the same time.").font(.note).foregroundStyle(Ink.secondary) }
        }
    }
}

/// How close each 5-hour window came to the limit, straight from the percentages Claude reports.
private struct LimitHistory: View {
    @Environment(AppModel.self) private var model
    private struct Peak: Identifiable { var id: Date, percent: Double }
    private var peaks: [Peak] {
        let since = Date().addingTimeInterval(-30 * 86_400), clock = LocalClock.india
        return Dictionary(grouping: model.readings.filter { $0.provider == .anthropic && $0.window == .fiveHour && $0.observedAt > since }, by: { clock.startOfDay(clock.dayIndex($0.observedAt)) })
            .map { Peak(id: $0.key, percent: $0.value.map(\.usedPercent).max() ?? 0) }.sorted { $0.id < $1.id }
    }
    var body: some View {
        let peaks = peaks
        if peaks.count > 1 {
            VStack(alignment: .leading, spacing: Gap.m) {
                SectionHeader("Claude's 5-hour limit", "Highest percentage reached each day") { BasisTag(basis: .observed) }
                Chart {
                    ForEach(peaks) { peak in
                        BarMark(x: .value("Day", peak.id, unit: .day, calendar: LocalClock.india.calendar), y: .value("Used", peak.percent), width: .ratio(0.5)).foregroundStyle(levelColor(peak.percent / 100, base: Ink.blue)).cornerRadius(3)
                    }
                    RuleMark(y: .value("Limit", 100)).foregroundStyle(Ink.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .annotation(position: .top, alignment: .trailing) { Text("Limit, 100%").font(.small).foregroundStyle(Ink.secondary) }
                }
                .chartYScale(domain: 0.0...115.0)
                .chartYAxis { AxisMarks(position: .leading, values: [0, 50, 100]) { value in AxisGridLine().foregroundStyle(Ink.hairline); AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(.small).foregroundStyle(Ink.tertiary) } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { value in AxisValueLabel { if let date = value.as(Date.self) { Text(LocalClock.india.format(date, "d MMM")).font(.small).foregroundStyle(Ink.tertiary) } } } }
                .frame(height: 150)
                if peaks.contains(where: { $0.percent >= 80 }) {
                    HStack(spacing: Gap.m) {
                        ChartKey(color: Ink.blue, text: "Under 80%")
                        ChartKey(color: Ink.amberFill, text: "80% or more")
                        if peaks.contains(where: { $0.percent >= 95 }) { ChartKey(color: Ink.red, text: "95% or more") }
                    }
                }
            }
        }
    }
}

/// What the money buys. Paid amounts and estimates never share a figure.
private struct ValueSection: View {
    @Environment(AppModel.self) private var model
    var dashboard: Dashboard
    var body: some View {
        VStack(alignment: .leading, spacing: Gap.l) {
            SectionHeader("What it's worth", "More tokens don't mean more done, so value comes only from hours you enter yourself")
            HStack(alignment: .top, spacing: Gap.l) {
                Stat(label: "Per active day", value: dashboard.costPerActiveDay.map { INRFormat.string($0) }, note: dashboard.costPerActiveDay == nil ? "Needs 7 tracked days" : nil)
                Stat(label: "Per session", value: dashboard.costPerSession.map { INRFormat.string($0) })
                Stat(label: "Unused allowance", value: dashboard.estimatedWaste.map { INRFormat.string($0) }, note: "Estimate: the share of each price matching unused limits")
                Stat(label: "Your hours, in rupees", value: dashboard.productivity.map { INRFormat.string($0.value) }, note: dashboard.productivity.flatMap { value in value.multiple.map { "\($0)× what you pay" } } ?? "Enter hours saved below")
            }
            ForEach(dashboard.report.insights.filter { $0.costPerMillionFreshTokens != nil }) { item in
                HStack(spacing: Gap.s) {
                    ProviderMark(provider: model.descriptor(item.provider), size: 20)
                    Text(item.name).font(.rowTitle).foregroundStyle(Ink.text)
                    Spacer()
                    Text("\(INRFormat.string(item.costPerMillionFreshTokens ?? 0)) per million tokens, cache reads excluded").font(.system(size: 12).monospacedDigit()).foregroundStyle(Ink.secondary)
                }
            }
            HStack(spacing: Gap.l) {
                NumberField("Hours saved a month", value: model.binding(\.hoursSaved), prompt: "Optional", waits: true)
                NumberField("Value of an hour", value: model.binding(\.hourlyValue), prefix: "₹", prompt: "Optional", waits: true)
                Spacer()
            }
        }
        .panel()
    }
}
