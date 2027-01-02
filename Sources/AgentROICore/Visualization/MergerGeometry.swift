#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum PathCommand: Equatable, Sendable {
    case move(CGPoint), line(CGPoint), cubic(CGPoint, CGPoint, CGPoint), close
}

/// The numbers behind the merger. Every field is continuous, so any change, including dragging the workload slider, can be interpolated.
public struct MergerInput: Equatable, Sendable {
    public var sources: [Double]
    /// Price of the alternative, and usage charges expected on top of it.
    public var plan: Double, extra: Double
    /// 0 shows the current subscriptions, 1 shows the alternative.
    public var merge: Double
    public init(sources: [Double], plan: Double = 0, extra: Double = 0, merge: Double = 0) { self.sources = sources; self.plan = plan; self.extra = extra; self.merge = merge }
    public var current: Double { sources.reduce(0, +) }
    public var proposed: Double { plan + extra }
    /// The figures on the way from one state to the other. Total and saving add up to today's cost on every frame, and so do their parts.
    public var shownTotal: Double { current + (proposed - current) * merge }
    public var shownSaving: Double { current - shownTotal }
    public var shownExtra: Double { extra * merge }
    public var shownPlan: Double { shownTotal - shownExtra }
}

public struct Ribbon: Sendable, Identifiable {
    public enum Role: Hashable, Sendable {
        /// A current subscription flowing in, and the same money carrying on out the other side.
        case source(Int), continuing(Int)
        case plan, savings, extra
        /// Spending above today's total, joining from below.
        case added
    }
    public var role: Role
    public var id: Role { role }
    public var thickness: CGFloat
    public var opacity: Double
    public var from: CGPoint, to: CGPoint
    /// Horizontal run-on past `to` (inflow) or before `from` (outflow), which hides the seam behind the lens.
    var lead: CGFloat, tail: CGFloat

    /// Centre line position, for light travelling along the ribbon.
    public func point(_ t: Double) -> CGPoint {
        let length = lead + (to.x - from.x) + tail, x = CGFloat(min(1, max(0, t))) * length
        if x < lead { return CGPoint(x: from.x - lead + x, y: from.y) }
        if x > lead + (to.x - from.x) { return CGPoint(x: to.x + (x - lead - (to.x - from.x)), y: to.y) }
        let u = (x - lead) / max(0.001, to.x - from.x), eased = u * u * (3 - 2 * u)
        return CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * eased)
    }

    private func edge(_ dy: CGFloat) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
        let mid = (from.x + to.x) / 2
        return (CGPoint(x: from.x, y: from.y + dy), CGPoint(x: mid, y: from.y + dy), CGPoint(x: mid, y: to.y + dy), CGPoint(x: to.x, y: to.y + dy))
    }
    /// The upper rim, where light catches.
    public var rim: [PathCommand] {
        let top = edge(0.5 - thickness / 2)
        return [.move(CGPoint(x: from.x - lead, y: top.0.y)), .line(top.0), .cubic(top.1, top.2, top.3), .line(CGPoint(x: to.x + tail, y: top.3.y))]
    }
    public var outline: [PathCommand] {
        let h = thickness / 2, top = edge(-h), bottom = edge(h)
        return [.move(CGPoint(x: from.x - lead, y: from.y - h)), .line(top.0), .cubic(top.1, top.2, top.3), .line(CGPoint(x: to.x + tail, y: to.y - h)),
                .line(CGPoint(x: to.x + tail, y: to.y + h)), .line(bottom.3), .cubic(bottom.2, bottom.1, bottom.0), .line(CGPoint(x: from.x - lead, y: from.y + h)), .close]
    }
}

public struct MergerGeometry: Sendable {
    public var ribbons: [Ribbon] = []
    /// Where the total sits.
    public var lens: CGRect = .zero
    /// Left end of each source ribbon, for its label.
    public var sourceAnchors: [CGPoint] = []
    public var savingsAnchor: CGPoint = .zero, planAnchor: CGPoint = .zero, extraAnchor: CGPoint = .zero, addedAnchor: CGPoint = .zero

    public init(_ input: MergerInput, size: CGSize, leading: CGFloat = 176, trailing: CGFloat = 196) {
        let width = max(size.width, leading + trailing + 220), height = max(size.height, 160), middle = height / 2
        let current = input.current, proposed = input.proposed, m = CGFloat(min(1, max(0, input.merge)))
        let added = max(0, proposed - current), saved = max(0, current - proposed)
        // Both states share one scale, so thickness always means the same number of rupees.
        let reference = max(current, current + (proposed - current) * Double(m), 1), band = min(height * 0.34, 128)
        func thick(_ value: Double) -> CGFloat { value <= 0 ? 0 : max(2, CGFloat(value / reference) * band) }

        let lensSize = CGSize(width: min(268, width * 0.3), height: min(height * 0.5, 156)), centre = leading + (width - leading - trailing) / 2
        lens = CGRect(x: centre - lensSize.width / 2, y: middle - lensSize.height / 2, width: lensSize.width, height: lensSize.height)
        let inner = lens.minX + 6, outer = lens.maxX - 6, end = width - trailing

        // Inflow: evenly spaced on the left, stacked edge to edge at the lens.
        let count = input.sources.count, gap = 5 * (1 - m), room = height * 0.8, slot = count > 0 ? room / CGFloat(count) : room
        let widths = input.sources.map(thick), addedWidth = thick(added) * m
        var y = middle - (widths.reduce(0, +) + gap * CGFloat(max(0, count - 1)) + addedWidth) / 2
        for (index, w) in widths.enumerated() {
            let start = CGPoint(x: leading, y: count == 1 ? middle : height * 0.1 + slot * (CGFloat(index) + 0.5))
            sourceAnchors.append(start)
            ribbons.append(Ribbon(role: .source(index), thickness: w, opacity: 1, from: start, to: CGPoint(x: inner - 26, y: y + w / 2), lead: 0, tail: lensSize.width / 2 + 26))
            y += w + gap
        }
        addedAnchor = CGPoint(x: leading + (inner - leading) * 0.42, y: height - 10)
        if addedWidth > 0.5 { ribbons.append(Ribbon(role: .added, thickness: addedWidth, opacity: Double(m), from: addedAnchor, to: CGPoint(x: inner - 4, y: y - gap + addedWidth / 2), lead: 0, tail: lensSize.width / 2 + 4)) }

        // Outflow today: the same colours carry on.
        var out = middle - (widths.reduce(0, +) + gap * CGFloat(max(0, count - 1))) / 2
        if m < 1 {
            for (index, w) in widths.enumerated() {
                let level = CGPoint(x: outer, y: out + w / 2)
                ribbons.append(Ribbon(role: .continuing(index), thickness: w, opacity: Double((1 - m) * (1 - m)), from: level, to: CGPoint(x: end, y: level.y), lead: lensSize.width / 2, tail: 0))
                out += w + gap
            }
        }
        // Outflow with the alternative: savings peel away upward, extra charges downward.
        let s = thick(saved), p = thick(input.plan), e = thick(input.extra), stack = s + p + e, top = middle - stack / 2
        // Room for a stream above or below opens gradually, so nothing jumps when a saving or a charge first appears.
        func opening(_ value: Double) -> CGFloat { CGFloat(min(1, value / max(1, current * 0.08))) }
        let planY = middle + height * 0.1 * opening(saved) - height * 0.06 * opening(input.extra)
        func outflow(_ role: Ribbon.Role, _ w: CGFloat, at level: CGFloat, to target: CGFloat) -> CGPoint {
            let goal = CGPoint(x: end, y: level + (target - level) * m)
            if w > 0, m > 0 { ribbons.append(Ribbon(role: role, thickness: w, opacity: Double(m), from: CGPoint(x: outer, y: level), to: goal, lead: lensSize.width / 2, tail: 0)) }
            return goal
        }
        savingsAnchor = outflow(.savings, s, at: top + s / 2, to: min(height * 0.22, planY - p / 2 - s / 2 - 34))
        planAnchor = outflow(.plan, p, at: top + s + p / 2, to: planY)
        extraAnchor = outflow(.extra, e, at: top + s + p + e / 2, to: max(height * 0.84, planY + p / 2 + e / 2 + 34))
    }
}
