import Foundation

/// A provider-reported limit window. Lengths come from the provider, so unusual windows still work.
public struct QuotaWindow: Hashable, Codable, Sendable, Identifiable, Comparable {
    public var minutes: Int
    public var id: Int { minutes }
    public init(minutes: Int) { self.minutes = minutes }
    public static let fiveHour = QuotaWindow(minutes: 300)
    public static let weekly = QuotaWindow(minutes: 10_080)
    public static let monthly = QuotaWindow(minutes: 43_200)
    public var duration: TimeInterval { Double(minutes) * 60 }
    public var title: String {
        switch minutes {
        case 300: "5-hour"
        case 10_080: "Weekly"
        case 43_200: "Monthly"
        case let m where m % 1_440 == 0: "\(m / 1_440)-day"
        case let m where m % 60 == 0: "\(m / 60)-hour"
        default: "\(minutes)-min"
        }
    }
    public static func < (a: QuotaWindow, b: QuotaWindow) -> Bool { a.minutes < b.minutes }
}

/// One observation of how much of a limit was used, straight from the provider.
public struct QuotaReading: Codable, Hashable, Sendable, Identifiable {
    public var provider: ProviderID
    public var window: QuotaWindow
    public var usedPercent: Double
    public var resetsAt: Date?
    public var observedAt: Date
    public var id: String { "\(provider.rawValue)|\(window.minutes)|\(Int(observedAt.timeIntervalSince1970))" }
    public init(provider: ProviderID, window: QuotaWindow, usedPercent: Double, resetsAt: Date?, observedAt: Date) {
        self.provider = provider; self.window = window; self.usedPercent = usedPercent; self.resetsAt = resetsAt; self.observedAt = observedAt
    }
}

public enum QuotaStatus: Equatable, Sendable {
    case live(percent: Double, resetsAt: Date?, observedAt: Date)
    /// The window rolled over after our last observation. Usage since then is unknown, not zero.
    case rolledOver(at: Date)
    case unknown

    public static func resolve(_ readings: [QuotaReading], provider: ProviderID, window: QuotaWindow, now: Date) -> QuotaStatus {
        guard let latest = readings.filter({ $0.provider == provider && $0.window == window && $0.observedAt <= now })
            .max(by: { $0.observedAt < $1.observedAt }) else { return .unknown }
        let expiry = latest.resetsAt ?? latest.observedAt.addingTimeInterval(window.duration)
        return now >= expiry ? .rolledOver(at: expiry) : .live(percent: latest.usedPercent, resetsAt: latest.resetsAt, observedAt: latest.observedAt)
    }
    public var percent: Double? { if case .live(let p, _, _) = self { p } else { nil } }
}

public enum QuotaHistory {
    /// Highest usage seen in each window since a date.
    public static func peaks(_ readings: [QuotaReading], provider: ProviderID, since: Date) -> [QuotaWindow: Double] {
        readings.filter { $0.provider == provider && $0.observedAt >= since }
            .reduce(into: [:]) { $0[$1.window] = max($0[$1.window] ?? 0, $1.usedPercent) }
    }
    /// How many separate windows we have evidence for (five-minute jitter in reset times is tolerated).
    public static func windowsObserved(_ readings: [QuotaReading], provider: ProviderID, window: QuotaWindow, since: Date) -> Int {
        Set(readings.filter { $0.provider == provider && $0.window == window && $0.observedAt >= since }
            .compactMap { $0.resetsAt.map { Int($0.timeIntervalSince1970 / 300) } }).count
    }
}

/// A burst of activity that fits one five-hour limit: it opens with the first request and lasts five hours.
public struct ActivityWindow: Identifiable, Hashable, Sendable {
    public var start: Date
    public var tokens: TokenCounts
    public var requests: Int
    public var sessions: Int
    public var id: Date { start }
    public var end: Date { start.addingTimeInterval(QuotaWindow.fiveHour.duration) }

    public static func compute(_ events: [UsageEvent], length: TimeInterval = QuotaWindow.fiveHour.duration) -> [ActivityWindow] {
        var windows: [ActivityWindow] = [], ids: Set<String> = []
        for event in events.lazy.filter({ !$0.isDaily }).sorted(by: { $0.timestamp < $1.timestamp }) {
            if windows.isEmpty || event.timestamp >= windows[windows.count - 1].start.addingTimeInterval(length) {
                windows.append(ActivityWindow(start: event.timestamp, tokens: .init(), requests: 0, sessions: 0)); ids = []
            }
            let last = windows.count - 1
            windows[last].tokens += event.tokens ?? .init()
            windows[last].requests += 1
            if let id = event.sessionID { ids.insert(id) }
            windows[last].sessions = ids.count
        }
        return windows
    }
}
