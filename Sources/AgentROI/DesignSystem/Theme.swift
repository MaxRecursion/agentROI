import AgentROICore
import AppKit
import SwiftUI

/// Colour carries meaning here: mint is money saved, amber is extra cost or a limit getting close, blue is anything you can touch.
enum Ink {
    static let window = adaptive(0xF3F4F7, 0x0F1115)
    static let surface = adaptive(0xFFFFFF, 0x161A20)
    static let raised = adaptive(0xFFFFFF, 0x1D222A)
    static let well = adaptive(0xE9EBEF, 0x0B0D10)
    static let text = adaptive(0x14171C, 0xF2F4F7)
    static let secondary = adaptive(0x566070, 0xA6AEBB)
    static let tertiary = adaptive(0x737D8C, 0x7C8594)
    static let hairline = adaptive(0xDFE2E8, 0x272C35)
    static let mint = adaptive(0x00805C, 0x3DDCA0)
    static let amber = adaptive(0xA86200, 0xFFB84D)
    static let blue = adaptive(0x0A62E6, 0x4C9DFF)
    static let red = adaptive(0xC62F2F, 0xFF7070)
    static let mintGlow = adaptive(0x12B886, 0x3DDCA0)
    static let amberGlow = adaptive(0xF0A020, 0xFFB84D)
    /// Amber for bars and rings. The text amber is darker, and turns to brown over a large area.
    static let amberFill = adaptive(0xC47A00, 0xFFB84D)

    /// One hue from quiet to loud, for amounts of activity.
    static let heat: [Color] = [adaptive(0xCFE0FB, 0x1C2F4A), adaptive(0xA3C5F8, 0x244874), adaptive(0x6FA3F2, 0x2E66A8), adaptive(0x3B7DE8, 0x3C86DA), adaptive(0x0A55CC, 0x6DB2FF)]

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension ProviderDescriptor {
    var color: Color { Ink.adaptive(accentLightHex ?? accentHex, accentHex) }
}

enum Gap { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 20, xl: CGFloat = 32, xxl: CGFloat = 48 }

extension Font {
    /// Rounded figures for money and percentages, with digits that never shift sideways while they change.
    static func figure(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded).monospacedDigit() }
    static let screenTitle = Font.system(size: 26, weight: .semibold)
    static let sectionTitle = Font.system(size: 16, weight: .semibold)
    static let rowTitle = Font.system(size: 13, weight: .medium)
    static let note = Font.system(size: 12)
    static let small = Font.system(size: 11)
}

extension Animation {
    static let settle = Animation.spring(duration: 0.55, bounce: 0.16)
    static let merge = Animation.spring(duration: 1.1, bounce: 0.1)
    static let touch = Animation.spring(duration: 0.28, bounce: 0.2)
}

extension Verdict {
    var color: Color {
        switch self { case .covers: Ink.mint; case .coversWithExtra, .falls: Ink.amber; case .missingFeature: Ink.red; default: Ink.secondary }
    }
    var symbol: String {
        switch self {
        case .covers: "checkmark.circle.fill"
        case .coversWithExtra: "plus.circle.fill"
        case .falls: "exclamationmark.triangle.fill"
        case .trialNeeded: "flask"
        case .missingData: "questionmark.circle"
        case .missingFeature: "xmark.circle.fill"
        case .priceUnknown: "indianrupeesign.circle"
        }
    }
}
extension LimitRisk {
    var color: Color { switch self { case .low: Ink.mint; case .moderate: Ink.secondary; case .high: Ink.amber; case .exceeded: Ink.red; case .unknown: Ink.tertiary } }
}

/// What a usage percentage means for the person looking at it.
func levelColor(_ share: Double, base: Color) -> Color { share >= 0.95 ? Ink.red : share >= 0.8 ? Ink.amberFill : base }

enum When {
    static func ago(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "never" }
        let seconds = now.timeIntervalSince(date)
        switch seconds {
        case ..<90: return "just now"
        case ..<5_400: return "\(Int(seconds / 60)) min ago"
        case ..<86_400: return "\(Int((seconds / 3_600).rounded())) h ago"
        default: return day(date, now: now)
        }
    }
    static func day(_ date: Date, now: Date = Date()) -> String {
        let clock = LocalClock.india, sameYear = clock.format(date, "yyyy") == clock.format(now, "yyyy")
        return clock.format(date, sameYear ? "d MMM" : "d MMM yyyy")
    }
    static func remaining(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up))), days = total / 86_400, hours = total % 86_400 / 3_600, minutes = total % 3_600 / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return minutes > 0 ? "\(minutes)m \(total % 60)s" : "\(total)s"
    }
}
