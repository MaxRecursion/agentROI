import Foundation

public struct Heatmap: Sendable {
    public enum Level: Hashable, Sendable { case unknown, none, step(Int) }
    public struct Cell: Identifiable, Hashable, Sendable { public var day: Int, date: Date, column: Int, row: Int, value: Int, level: Level; public var id: Int { day } }
    public struct MonthLabel: Identifiable, Hashable, Sendable { public var text: String, column: Int; public var id: Int { column } }
    public static let steps = 5
    public var cells: [Cell] = [], months: [MonthLabel] = [], columns: Int

    /// Weeks run left to right, Monday at the top. Shades follow quantiles so one huge day doesn't flatten the rest.
    public init(days: [UsageAnalytics.Day], value: (UsageAnalytics.Day) -> Int, weeks: Int = 26, now: Date, clock: LocalClock = .india) {
        columns = weeks
        let today = clock.dayIndex(now), weekday = (clock.weekday(today) + 6) % 7, start = today - weekday - (weeks - 1) * 7
        let known = Dictionary(uniqueKeysWithValues: days.map { ($0.index, value($0)) }), firstKnown = days.first?.index
        let active = known.filter { $0.key >= start && $0.value > 0 }.values.sorted()
        var lastMonth = ""
        for day in start...today {
            let column = (day - start) / 7, row = (day - start) % 7, count = known[day] ?? 0, date = clock.startOfDay(day)
            let level: Level
            if firstKnown == nil || day < firstKnown! { level = .unknown } else if count == 0 { level = .none } else {
                let rank = active.partitioningIndex { $0 >= count }
                level = .step(active.count < Self.steps ? Self.steps : min(Self.steps, 1 + rank * Self.steps / active.count))
            }
            cells.append(Cell(day: day, date: date, column: column, row: row, value: count, level: level))
            let month = clock.format(date, "MMM")
            if row == 0, month != lastMonth { if (months.last?.column ?? -3) < column - 2 { months.append(MonthLabel(text: month, column: column)) }; lastMonth = month }
        }
    }
}

extension Array {
    /// First index whose element satisfies the predicate, in an array already partitioned by it.
    func partitioningIndex(_ belongsAfter: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high { let mid = (low + high) / 2; if belongsAfter(self[mid]) { high = mid } else { low = mid + 1 } }
        return low
    }
}
