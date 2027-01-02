import Foundation

public enum RefreshTask: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case claudeLimits, claudeUsage, watchedFolder, codex, copilot, exchangeRate, market
    public var interval: TimeInterval {
        switch self {
        case .claudeLimits: 30
        case .claudeUsage, .watchedFolder: 300
        case .codex: 1_800
        case .copilot: 3_600
        case .exchangeRate: 86_400
        case .market: 7 * 86_400
        }
    }
}

/// Decides what is due. It compares wall-clock times, so anything missed while the Mac slept or the app was closed is simply due now.
public struct RefreshPolicy: Codable, Sendable {
    public var last: [RefreshTask: Date] = [:]
    public var failures: [RefreshTask: Int] = [:]
    public init() {}

    public func isDue(_ task: RefreshTask, now: Date) -> Bool {
        guard let last = last[task] else { return true }
        // A clock set backwards must not postpone work for days.
        return now < last || now.timeIntervalSince(last) >= wait(task)
    }
    public func due(now: Date) -> [RefreshTask] { RefreshTask.allCases.filter { isDue($0, now: now) } }
    public func next(_ task: RefreshTask, now: Date) -> Date { last[task].map { max(now, $0.addingTimeInterval(wait(task))) } ?? now }

    /// After a failure, retry in 5 minutes, then 10, 20... but never slower than the normal schedule.
    private func wait(_ task: RefreshTask) -> TimeInterval {
        let failed = failures[task] ?? 0
        return failed == 0 ? task.interval : min(task.interval, 300 * pow(2, Double(min(failed, 10) - 1)))
    }
    public mutating func record(_ task: RefreshTask, succeeded: Bool, at now: Date) {
        last[task] = now
        failures[task] = succeeded ? nil : (failures[task] ?? 0) + 1
    }
}
