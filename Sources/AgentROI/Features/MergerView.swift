import AgentROICore
import SwiftUI

struct MergerSource: Identifiable, Equatable {
    var id: UUID
    var name: String
    var color: Color
    var amount: Double
}
struct MergerTarget: Equatable {
    var name: String
    var color: Color
    var plan: Double
    var extra: Double
    /// Extra charges aren't known, so the saving shown is the most it could be.
    var isCeiling: Bool
}

/// The app's signature. Every subscription is a ribbon as wide as its price; choosing an alternative merges them and lets the saving flow away.
struct MergerView: View {
    var sources: [MergerSource]
    var target: MergerTarget?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.controlActiveState) private var activity
    @Environment(\.self) private var environment
    @State private var lastTarget: MergerTarget?
    @State private var isAwake = false
    @State private var stirred = 0
    @State private var pulse = 0

    private var flow: FlowVector {
        // With nothing chosen the "alternative" is today's spending, so a saving always grows from zero and shrinks back to it.
        let total = sources.reduce(0) { $0 + $1.amount }, tint = ((target ?? lastTarget)?.color ?? Ink.blue).resolve(in: environment)
        return FlowVector([target?.plan ?? total, target?.extra ?? 0, target == nil ? 0 : 1, isAwake ? 1 : 0, Double(tint.red), Double(tint.green), Double(tint.blue)] + sources.map(\.amount))
    }

    var body: some View {
        MergerStage(flow: flow, sources: sources, target: target ?? lastTarget, isFlowing: isAwake && !still && activity != .inactive, pulse: pulse)
            .onAppear { lastTarget = target; stirred += 1 }
            .onChange(of: target) { if let target { lastTarget = target }; stirred += 1 }
            .onChange(of: target?.name) { if !still { pulse += 1 } }
            .onHover { if $0 { stirred += 1 } }
            .task(id: stirred) {
                // Light runs along the ribbons after something changes, then rests so an idle window costs nothing.
                guard !still, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
                withAnimation(.easeIn(duration: 0.8)) { isAwake = true }
                try? await Task.sleep(for: .seconds(9))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 1.6)) { isAwake = false }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
    }

    private var summary: String {
        let now = sources.map { "\($0.name), \(INRFormat.string(Decimal($0.amount).rounded(0)))" }.joined(separator: "; "), total = sources.reduce(0) { $0 + $1.amount }
        guard let target else { return "You pay \(INRFormat.string(Decimal(total).rounded(0))) a month: \(now)." }
        let change = total - target.plan - target.extra
        return "Replacing \(now) with \(target.name) at \(INRFormat.string(Decimal(target.plan + target.extra).rounded(0))) a month \(change >= 0 ? "saves" : "adds") \(INRFormat.string(Decimal(abs(change)).rounded(0))) a month."
    }
}

/// Plain numbers the animation system can interpolate together, so ribbons, labels and figures never drift apart.
struct FlowVector: VectorArithmetic {
    var values: [Double]
    init(_ values: [Double] = []) { self.values = values }
    subscript(_ index: Int) -> Double { index < values.count ? values[index] : 0 }
    static var zero: FlowVector { FlowVector() }
    private static func zip(_ a: FlowVector, _ b: FlowVector, _ combine: (Double, Double) -> Double) -> FlowVector { FlowVector((0..<max(a.values.count, b.values.count)).map { combine(a[$0], b[$0]) }) }
    static func + (a: FlowVector, b: FlowVector) -> FlowVector { zip(a, b, +) }
    static func - (a: FlowVector, b: FlowVector) -> FlowVector { zip(a, b, -) }
    mutating func scale(by factor: Double) { for index in values.indices { values[index] *= factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// Smoothstep: starts and stops gently.
private func ease(_ value: Double) -> Double { let t = min(1, max(0, value)); return t * t * (3 - 2 * t) }

private struct MergerStage: View, Animatable {
    var flow: FlowVector
    var sources: [MergerSource]
    var target: MergerTarget?
    var isFlowing: Bool
    /// Goes up each time a different plan is chosen.
    var pulse: Int
    /// The lens takes a breath as the ribbons meet inside it.
    private struct Breath { var scale = 1.0; var light = 0.0 }
    var animatableData: FlowVector { get { flow } set { flow = newValue } }
    private let leading: CGFloat = 176, trailing: CGFloat = 196

    var body: some View {
        GeometryReader { proxy in
            let input = MergerInput(sources: sources.indices.map { max(0, flow[7 + $0]) }, plan: max(0, flow[0]), extra: max(0, flow[1]), merge: min(1, max(0, flow[2])))
            let geometry = MergerGeometry(input, size: proxy.size, leading: leading, trailing: trailing)
            let tint = Color(.sRGB, red: flow[4], green: flow[5], blue: flow[6])
            ZStack(alignment: .topLeading) {
                RibbonCanvas(ribbons: geometry.ribbons, sourceColors: sources.map(\.color), tint: tint, merge: input.merge, glow: min(1, max(0, flow[3])), isFlowing: isFlowing)
                SourceLabels(sources: sources, amounts: input.sources, heights: geometry.sourceAnchors.map(\.y), width: leading - 14).equatable()
                LensFigures(input: input, name: target?.name ?? "").floatingGlass(radius: 34)
                    .frame(width: geometry.lens.width, height: geometry.lens.height)
                    .keyframeAnimator(initialValue: Breath(), trigger: pulse) { lens, breath in
                        lens.overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(tint.opacity(breath.light), lineWidth: 1.5)).scaleEffect(breath.scale)
                    } keyframes: { _ in
                        KeyframeTrack(\Breath.scale) {
                            CubicKeyframe(0.975, duration: 0.18)
                            SpringKeyframe(1.02, duration: 0.3)
                            SpringKeyframe(1.0, duration: 0.5)
                        }
                        KeyframeTrack(\Breath.light) {
                            CubicKeyframe(0.9, duration: 0.4)
                            CubicKeyframe(0.0, duration: 0.9)
                        }
                    }
                    .position(x: geometry.lens.midX, y: geometry.lens.midY)
                OutcomeFigures(input: input, name: target?.name ?? "", isCeiling: target?.isCeiling == true, savings: geometry.savingsAnchor.y, plan: geometry.planAnchor.y, extra: geometry.extraAnchor.y)
                    .frame(width: trailing - 12, height: proxy.size.height).position(x: proxy.size.width - trailing / 2 + 6, y: proxy.size.height / 2)
            }
        }
    }
}

/// These stand still while an alternative is tried on, so they are only laid out when the subscriptions change.
private struct SourceLabels: View, Equatable {
    var sources: [MergerSource]
    var amounts: [Double]
    var heights: [CGFloat]
    var width: CGFloat
    var body: some View {
        // Without a stack of its own, a view that is compared before it is redrawn puts its parts under each other.
        ZStack {
            ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                if index < heights.count {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(source.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.text).lineLimit(1)
                        Text(rupees(amounts[index])).font(.figure(12, .medium)).foregroundStyle(Ink.secondary)
                    }
                    .frame(width: width, alignment: .trailing).position(x: width / 2, y: heights[index])
                }
            }
        }
    }
}

private func rupees(_ value: Double) -> String { INRFormat.string(Decimal(value).rounded(0)) }

/// The total in the middle. It changes on every frame while the ribbons merge, so it is drawn instead of laid out.
private struct LensFigures: View {
    var input: MergerInput
    var name: String
    var body: some View {
        Canvas { context, size in
            let m = input.merge, x = size.width / 2, y = size.height / 2, width = size.width - 36
            func caption(_ text: String) -> Text { Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.secondary) }
            // One caption leaves before the other arrives.
            let leaving = ease(m / 0.4), arriving = ease((m - 0.5) / 0.5)
            context.write([caption("You pay now")], at: CGPoint(x: x, y: y - 35 - 6 * leaving), width: width, isCentred: true, opacity: 1 - leaving)
            context.write([caption("With \(name)")], at: CGPoint(x: x, y: y - 29 - 6 * arriving), width: width, isCentred: true, opacity: arriving)
            context.write([Text(rupees(input.shownTotal)).font(.figure(46)).foregroundStyle(Ink.text)], at: CGPoint(x: x, y: y), width: width, isCentred: true)
            context.write([Text("a month · \(rupees(input.shownTotal * 12)) a year").font(.system(size: 12).monospacedDigit()).foregroundStyle(Ink.secondary)], at: CGPoint(x: x, y: y + 35), width: width, isCentred: true)
        }
    }
}

/// What the alternative saves, costs and adds, beside the ribbons that carry it.
private struct OutcomeFigures: View {
    var input: MergerInput
    var name: String
    var isCeiling: Bool
    var savings: CGFloat, plan: CGFloat, extra: CGFloat
    var body: some View {
        Canvas { context, size in
            let saved = input.shownSaving, opacity = ease((input.merge - 0.45) / 0.55)
            func small(_ text: String) -> Text { Text(text).font(.note).foregroundStyle(Ink.secondary) }
            func figure(_ text: String) -> Text { Text(text).font(.figure(12, .medium)).foregroundStyle(Ink.secondary) }
            if abs(saved) > 0.5 {
                let caption = saved < 0 ? "more a month" : isCeiling ? "saved a month, at most" : "saved a month"
                context.write([Text(rupees(abs(saved))).font(.figure(26)).foregroundStyle(saved < 0 ? Ink.amber : Ink.mint), small(caption), figure("\(rupees(abs(saved) * 12)) a year")], at: CGPoint(x: 0, y: savings), width: size.width, opacity: opacity)
            }
            context.write([Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.text), figure(rupees(input.shownPlan))], at: CGPoint(x: 0, y: plan), width: size.width, opacity: opacity)
            if input.shownExtra > 0.5 {
                context.write([Text(rupees(input.shownExtra)).font(.figure(17)).foregroundStyle(Ink.amber), small("expected extra usage")], at: CGPoint(x: 0, y: extra), width: size.width, opacity: opacity)
            }
        }
    }
}

private extension GraphicsContext {
    /// Lines of text under each other, with the point in the middle of their height. A line too long for its column shrinks.
    func write(_ lines: [Text], at point: CGPoint, width: CGFloat, isCentred: Bool = false, opacity: Double = 1) {
        guard opacity > 0.01 else { return }
        let set = lines.map { line in
            let text = resolve(line)
            return (text: text, size: text.measure(in: CGSize(width: 4_000, height: 400)))
        }
        var top = point.y - (set.reduce(0) { $0 + $1.size.height } + CGFloat(set.count - 1)) / 2
        for line in set {
            let fit = min(1, width / max(1, line.size.width)), left = isCentred ? point.x - line.size.width * fit / 2 : point.x
            var context = self
            // On whole pixels, so text at rest is sharp.
            context.translateBy(x: (left * 2).rounded() / 2, y: (top * 2 + line.size.height * (1 - fit)).rounded() / 2)
            context.scaleBy(x: fit, y: fit)
            context.opacity = opacity
            context.draw(line.text, at: .zero, anchor: .topLeading)
            top += line.size.height + 1
        }
    }
}

private struct RibbonCanvas: View {
    var ribbons: [Ribbon]
    var sourceColors: [Color]
    var tint: Color
    var merge: Double
    var glow: Double
    var isFlowing: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 40, paused: !isFlowing)) { timeline in
            Canvas { context, _ in
                let time = timeline.date.timeIntervalSinceReferenceDate
                for ribbon in ribbons where ribbon.thickness > 0.2 && reach(ribbon.role) > 0.01 { draw(ribbon, in: context, time: time) }
            }
        }
        .accessibilityHidden(true)
    }

    private func color(_ role: Ribbon.Role) -> Color {
        switch role {
        case .source(let index), .continuing(let index): index < sourceColors.count ? sourceColors[index] : Ink.secondary
        case .plan: tint
        case .savings: Ink.mintGlow
        case .extra, .added: Ink.amberGlow
        }
    }

    private func rhythm(_ role: Ribbon.Role) -> Double {
        switch role { case .source(let index), .continuing(let index): Double(index * 37 % 100) / 100; case .plan: 0.4; case .savings: 0.62; case .extra: 0.81; case .added: 0.93 }
    }

    /// How much of its length a ribbon covers. Today's strands drain into the lens before the new ones pour out of it.
    private func reach(_ role: Ribbon.Role) -> Double {
        switch role {
        case .source: 1
        case .continuing: 1 - ease(merge / 0.55)
        case .plan, .savings, .extra, .added: ease((merge - 0.2) / 0.8)
        }
    }

    private func draw(_ ribbon: Ribbon, in context: GraphicsContext, time: TimeInterval) {
        let path = Path(ribbon.outline), base = color(ribbon.role), reach = reach(ribbon.role), strength = min(1, reach * 4)
        let start = CGPoint(x: ribbon.from.x, y: 0), end = CGPoint(x: ribbon.to.x, y: 0)
        var isLuminous = false, stops: [Gradient.Stop]
        switch ribbon.role {
        case .source: stops = [.init(color: base.opacity(0), location: 0), .init(color: base.opacity(0.82), location: 0.22), .init(color: base.opacity(0.95), location: 1)]
        case .added: stops = [.init(color: base.opacity(0), location: 0), .init(color: base.opacity(0.82), location: 0.22 * reach), .init(color: base.opacity(0.95), location: 0.8 * reach), .init(color: base.opacity(reach > 0.99 ? 0.95 : 0), location: reach)]
        case .continuing, .plan: stops = [.init(color: base.opacity(0.95), location: 0), .init(color: base.opacity(0.75), location: 0.68 * reach), .init(color: base.opacity(0), location: reach)]
        case .savings, .extra: isLuminous = true; stops = [.init(color: base.opacity(0.92), location: 0), .init(color: base.opacity(0.88), location: 0.72 * reach), .init(color: base.opacity(0), location: reach)]
        }
        if isLuminous {
            context.drawLayer { layer in
                layer.opacity = strength * (scheme == .dark ? 0.55 : 0.3)
                layer.addFilter(.blur(radius: 16))
                layer.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: start, endPoint: end))
            }
        }
        context.drawLayer { layer in
            layer.opacity = strength
            layer.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: start, endPoint: end))
            layer.clip(to: path)
            layer.stroke(Path(ribbon.rim), with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.05), location: 0), .init(color: .white.opacity(0.42), location: 0.5 * reach), .init(color: .white.opacity(0), location: reach)]), startPoint: start, endPoint: end), lineWidth: 1)
            guard glow > 0.01, ribbon.thickness > 3 else { return }
            // Each ribbon gets its own rhythm, and wider ones carry slower, longer glints.
            let seed = rhythm(ribbon.role), speed = 0.16 + 0.05 * seed, length = 54 + ribbon.thickness
            for step in 0..<3 {
                let position = (time * speed + Double(step) / 3 + seed).truncatingRemainder(dividingBy: 1), centre = ribbon.point(position)
                // A glint never runs ahead of the ribbon that carries it.
                let along = (centre.x - ribbon.from.x) / max(1, ribbon.to.x - ribbon.from.x), carried = reach > 0.99 ? 1 : min(1, max(0, (reach - along) * 5))
                let fade = sin(position * .pi) * glow * carried * (scheme == .dark ? 0.3 : 0.38)
                let box = CGRect(x: centre.x - length / 2, y: centre.y - length / 2, width: length, height: length)
                layer.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(colors: [.white.opacity(fade), .clear]), center: centre, startRadius: 0, endRadius: length / 2))
            }
        }
    }
}

extension Path {
    init(_ commands: [PathCommand]) {
        self.init()
        for command in commands {
            switch command {
            case .move(let point): move(to: point)
            case .line(let point): addLine(to: point)
            case .cubic(let a, let b, let point): addCurve(to: point, control1: a, control2: b)
            case .close: closeSubpath()
            }
        }
    }
}
