import AgentROICore
import SwiftUI

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color(red: 0.06, green: 0.4, blue: 0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.touch, value: configuration.isPressed)
    }
}

/// Looks exactly like its label, and all of it can be clicked, also the space between its parts.
struct BareButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    /// Extra space around a small icon that also counts as the button.
    var reach: CGFloat = 0
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(reach).contentShape(Rectangle()).padding(-reach)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}
extension ButtonStyle where Self == BareButtonStyle {
    static var bare: BareButtonStyle { BareButtonStyle() }
    static var bareIcon: BareButtonStyle { BareButtonStyle(reach: 7) }
}

/// A borderless button that shows its edges only when the pointer is over it.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isOver = false
    var tint: Color = Ink.text
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium)).foregroundStyle(tint)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(Ink.text.opacity(configuration.isPressed ? 0.14 : isOver ? 0.1 : 0.06), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isOver = $0 }
            .animation(.touch, value: isOver)
    }
}

/// Segments with one highlight that slides between them.
struct SegmentBar<Value: Hashable>: View {
    var options: [(value: Value, label: String)]
    @Binding var selection: Value
    @Namespace private var space
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { withAnimation(.touch) { selection = option.value } } label: {
                    Text(option.label)
                        .font(.system(size: 12, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? Ink.text : Ink.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background { if isOn { Capsule().fill(Ink.raised).shadow(color: .black.opacity(0.16), radius: 3, y: 1).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.bare)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3).background(Ink.well, in: Capsule()).fixedSize()
    }
}

struct Tag: View {
    var text: String
    var symbol: String?
    var color: Color = Ink.secondary
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(color) }
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.text)
        }
        .padding(.horizontal, 8).padding(.vertical, 3.5)
        .background(color.opacity(0.13), in: Capsule())
        .fixedSize()
    }
}

/// A figure with its name. Nil shows as a dash with a reason, never as zero.
struct Stat: View {
    var label: String
    var value: String?
    var note: String?
    var size: CGFloat = 24
    var color: Color = Ink.text
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.note).foregroundStyle(Ink.secondary)
            Text(value ?? "–").font(.figure(size)).foregroundStyle(value == nil ? Ink.tertiary : color).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
            if let note { Text(note).font(.small).foregroundStyle(Ink.tertiary).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Whether a number was measured or worked out.
struct BasisTag: View {
    enum Basis { case observed, estimated }
    var basis: Basis
    var body: some View {
        Text(basis == .observed ? "Observed" : "Estimate").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Ink.hairline, style: StrokeStyle(lineWidth: 1, dash: basis == .observed ? [] : [3, 2])))
            .help(basis == .observed ? "Reported by the provider or its own files" : "Calculated from published prices. It isn't money you were charged.")
    }
}

/// Something that changes many times a second, in the space of the widest thing it can say.
/// Without this, every change in width makes the system lay out the whole window again.
struct Steady<Content: View>: View {
    var widest: String
    @ViewBuilder var content: () -> Content
    var body: some View { Text(widest).lineLimit(1).hidden().overlay(alignment: .trailing) { content().fixedSize() } }
}

/// Money or any figure that counts through the values in between, in step with the animation that changes it.
struct RollingFigure: View {
    var value: Double
    var widest: String?
    var format: (Double) -> String = { INRFormat.string(Decimal($0).rounded(0)) }
    var body: some View { Steady(widest: widest ?? format(value)) { Counting(value: value, format: format) } }

    private struct Counting: View, Animatable {
        var value: Double
        var format: (Double) -> String
        var animatableData: Double { get { value } set { value = newValue } }
        var body: some View { Text(format(value)) }
    }
}

/// Used share of a limit. Unknown is an empty dashed ring.
struct UsageRing<Centre: View>: View {
    var share: Double?
    var color: Color
    var width: CGFloat = 9
    @ViewBuilder var centre: () -> Centre
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            if let share {
                Circle().stroke(color.opacity(0.16), lineWidth: width)
                Circle().trim(from: 0, to: max(0.004, shown))
                    .stroke(levelColor(share, base: color), style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
                    // A fresh reading flares once, then settles.
                    .phaseAnimator([0.0, 1.0, 0.0], trigger: still ? 0 : share) { arc, flare in
                        arc.shadow(color: levelColor(share, base: color).opacity(0.3 + 0.5 * flare), radius: 6 + 5 * flare)
                    } animation: { $0 == 1 ? .easeOut(duration: 0.3) : .smooth(duration: 0.9) }
            } else {
                Circle().stroke(Ink.tertiary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 6]))
            }
            centre()
        }
        .padding(width / 2)
        .onAppear { withAnimation(still ? nil : .spring(duration: 1, bounce: 0.12)) { shown = min(1, share ?? 0) } }
        .onChange(of: share) { withAnimation(still ? nil : .settle) { shown = min(1, share ?? 0) } }
    }
}

/// Counts down without waking more often than the text changes.
struct Countdown: View {
    var to: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: to.timeIntervalSinceNow > 3_600 ? 30 : 1)) { context in
            Text(When.remaining(to.timeIntervalSince(context.date))).monospacedDigit().contentTransition(.numericText(countsDown: true))
                .animation(.smooth, value: When.remaining(to.timeIntervalSince(context.date)))
        }
    }
}

struct Meter: View {
    var share: Double?
    var color: Color = Ink.blue
    var height: CGFloat = 6
    var body: some View {
        Capsule().fill(Ink.text.opacity(0.08))
            .overlay { if let share { Level(share: min(1, max(0, share))).fill(color).animation(.settle, value: share) } }
            .frame(height: height)
            .accessibilityHidden(true)
    }

    /// Drawn instead of laid out, so a table full of meters can follow the workload slider.
    private struct Level: Shape {
        var share: Double
        var animatableData: Double { get { share } set { share = newValue } }
        func path(in rect: CGRect) -> Path {
            Capsule().path(in: CGRect(x: rect.minX, y: rect.minY, width: max(rect.height, rect.width * min(1, max(0, share))), height: rect.height))
        }
    }
}

struct ProviderMark: View {
    var provider: ProviderDescriptor
    var size: CGFloat = 26
    var body: some View {
        Image(systemName: provider.symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(provider.color)
            .frame(width: size, height: size)
            .background(provider.color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One entry of a chart's legend. The text stays in a text colour; the swatch carries the series.
struct ChartKey: View {
    var color: Color
    var text: String
    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 9, height: 9)
            Text(text).font(.small).foregroundStyle(Ink.secondary)
        }
    }
}

/// Places each label under the slider position it stands for, keeping the first and last inside the track.
struct TickRow: Layout {
    var positions: [Double]
    /// How far the middle of the knob stays from either end of the track.
    var inset: CGFloat = 10
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 300, height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, position) in zip(subviews, positions) {
            let size = view.sizeThatFits(.unspecified)
            let centre = inset + (bounds.width - inset * 2) * position
            let x = min(max(0, centre - size.width / 2), bounds.width - size.width)
            view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified)
        }
    }
}

struct SourceLinks: View {
    var sources: [SourceRef]
    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(sources) { source in
                Link(destination: source.url) { Label(source.title, systemImage: "arrow.up.right").font(.small).labelStyle(TrailingIconLabelStyle()) }
                    .buttonStyle(QuietButtonStyle(tint: Ink.blue)).help(source.url.absoluteString)
            }
        }
    }
}
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.title; configuration.icon.imageScale(.small) } }
}

/// Lays items out like words, wrapping to new lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for item in row.items { subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y + (row.height - item.size.height) / 2), proposal: ProposedViewSize(item.size)) }
        }
    }
    private struct Row { var y: CGFloat, width: CGFloat = 0, height: CGFloat = 0, items: [(index: Int, x: CGFloat, size: CGSize)] = [] }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row(y: 0)]
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified), x = rows[rows.count - 1].items.isEmpty ? 0 : rows[rows.count - 1].width + spacing
            if x + size.width > width, !rows[rows.count - 1].items.isEmpty { rows.append(Row(y: rows[rows.count - 1].y + rows[rows.count - 1].height + spacing)); rows[rows.count - 1].items.append((index, 0, size)); rows[rows.count - 1].width = size.width }
            else { rows[rows.count - 1].items.append((index, x, size)); rows[rows.count - 1].width = x + size.width }
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

extension View {
    /// A field without a visible label of its own. Hiding the label alone would also hide it from VoiceOver.
    func named(_ name: String) -> some View { labelsHidden().accessibilityLabel(name) }
}

/// A figure you type. It follows each keystroke, or waits until you finish when a half-typed value would do harm.
struct AmountField: View {
    var label: String
    @Binding var value: Decimal?
    var prefix: String?
    var prompt: String
    var waits = false
    @State private var text: String
    @FocusState private var isFocused: Bool
    init(_ label: String, value: Binding<Decimal?>, prefix: String? = nil, prompt: String = "0", waits: Bool = false) {
        self.label = label; _value = value; self.prefix = prefix; self.prompt = prompt; self.waits = waits
        _text = State(initialValue: AmountText.string(value.wrappedValue))
    }
    private var isReadable: Bool { text.isEmpty || AmountText.parse(text) != nil }
    var body: some View {
        HStack(spacing: 4) {
            if let prefix { Text(prefix).font(.figure(13, .medium)).foregroundStyle(Ink.secondary) }
            TextField(label, text: $text, prompt: Text(prompt)).textFieldStyle(.plain).font(.figure(14, .medium)).named(label)
                .foregroundStyle(isReadable ? Ink.text : Ink.red).focused($isFocused).onSubmit(commit)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Ink.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(isFocused ? Ink.blue.opacity(0.7) : .clear, lineWidth: 1.5).allowsHitTesting(false))
        .onChange(of: text) { if !waits, isReadable { value = AmountText.parse(text) } }
        .onChange(of: isFocused) { if !isFocused { commit() } }
        .onChange(of: value) { if AmountText.parse(text) != value { text = AmountText.string(value) } }
    }
    private func commit() {
        if isReadable { value = AmountText.parse(text) }
        text = AmountText.string(value)
    }
}

struct NumberField: View {
    var label: String
    @Binding var value: Decimal?
    var prefix: String?
    var prompt: String
    var width: CGFloat
    var waits: Bool
    init(_ label: String, value: Binding<Decimal?>, prefix: String? = nil, prompt: String = "0", width: CGFloat = 110, waits: Bool = false) { self.label = label; _value = value; self.prefix = prefix; self.prompt = prompt; self.width = width; self.waits = waits }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.note).foregroundStyle(Ink.secondary)
            AmountField(label, value: $value, prefix: prefix, prompt: prompt, waits: waits).frame(width: width)
        }
    }
}
