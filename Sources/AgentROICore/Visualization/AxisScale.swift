import Foundation

/// Round steps for an axis that starts at zero, chosen so the data fills the height of the chart.
public struct AxisScale: Equatable, Sendable {
    public var ticks: [Double]
    public var top: Double { ticks.last ?? 1 }
    public init(upTo maximum: Double, steps: Int = 3) {
        guard maximum > 0, maximum.isFinite, steps > 0 else { ticks = [0, 1]; return }
        let power = pow(10, floor(log10(maximum / Double(steps))))
        let sizes: [Double] = [1, 2, 2.5, 5, 10]
        let step = (sizes.first { $0 * power * Double(steps) >= maximum } ?? 10) * power
        ticks = (0...Int((maximum / step).rounded(.up))).map { Double($0) * step }
    }
}
