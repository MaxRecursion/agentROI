import Foundation

/// Calendar arithmetic pinned to one time zone. The app uses Asia/Kolkata for everything a person reads.
public struct LocalClock: Sendable {
    public static let india = LocalClock(timeZone: TimeZone(identifier: "Asia/Kolkata") ?? TimeZone(secondsFromGMT: 19_800)!)
    public static let utc = LocalClock(timeZone: TimeZone(secondsFromGMT: 0)!)

    public let timeZone: TimeZone
    public let calendar: Calendar

    public init(timeZone: TimeZone) {
        self.timeZone = timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_IN")
        self.calendar = calendar
    }

    /// Whole local days since 1970. Cheap enough to call once per usage event.
    public func dayIndex(_ date: Date) -> Int {
        Int(((date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
    }
    public func startOfDay(_ index: Int) -> Date {
        let utc = Double(index) * 86_400
        return Date(timeIntervalSince1970: utc - Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: utc))))
    }
    public func hour(_ date: Date) -> Int {
        let local = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        return Int((local / 3_600).rounded(.down)) - Int((local / 86_400).rounded(.down)) * 24
    }
    /// 0 = Sunday ... 6 = Saturday (1 January 1970 was a Thursday).
    public func weekday(_ index: Int) -> Int { ((index + 4) % 7 + 7) % 7 }

    public func monthInterval(containing date: Date) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 30 * 86_400)
    }
    public func format(_ date: Date, _ template: String) -> String { Formatters.shared.string(from: date, template, self) }
}

/// Making a formatter takes far longer than using one, and a moving slider asks for dates on every frame.
private final class Formatters: @unchecked Sendable {
    static let shared = Formatters()
    private let lock = NSLock()
    private var made: [String: DateFormatter] = [:]

    func string(from date: Date, _ template: String, _ clock: LocalClock) -> String {
        lock.lock(); defer { lock.unlock() }
        let key = clock.timeZone.identifier + " " + template
        if let formatter = made[key] { return formatter.string(from: date) }
        let formatter = DateFormatter()
        formatter.calendar = clock.calendar; formatter.timeZone = clock.timeZone; formatter.locale = Locale(identifier: "en_IN")
        formatter.dateFormat = template
        made[key] = formatter
        return formatter.string(from: date)
    }
}

public enum Timestamp {
    /// Fast ISO 8601 parser: "2026-12-31", "2026-12-31T23:59:59.123Z", "2026-12-31 23:59:59+05:30". Times without a zone are UTC.
    public static func parse(_ text: String) -> Date? {
        let b = Array(text.trimmingCharacters(in: .whitespaces).utf8)
        func number(_ start: Int, _ length: Int) -> Int? {
            guard start + length <= b.count else { return nil }
            var value = 0
            for i in start..<(start + length) {
                guard (48...57).contains(b[i]) else { return nil }
                value = value * 10 + Int(b[i] - 48)
            }
            return value
        }
        guard b.count >= 10, let year = number(0, 4), b[4] == 45, let month = number(5, 2), b[7] == 45, let day = number(8, 2),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        var seconds = Double(daysFromCivil(year, month, day)) * 86_400
        guard b.count > 10 else { return Date(timeIntervalSince1970: seconds) }
        guard b[10] == 84 || b[10] == 32, let hour = number(11, 2), let minute = number(14, 2), hour < 24, minute < 60 else { return nil }
        seconds += Double(hour * 3_600 + minute * 60)
        var i = 16
        if i < b.count, b[i] == 58, let s = number(17, 2) {
            seconds += Double(s); i = 19
            if i < b.count, b[i] == 46 {
                i += 1
                var scale = 0.1
                while i < b.count, (48...57).contains(b[i]) { seconds += Double(b[i] - 48) * scale; scale /= 10; i += 1 }
            }
        }
        if i < b.count, b[i] == 43 || b[i] == 45, let h = number(i + 1, 2) {
            let m = number(i + 4, 2) ?? number(i + 3, 2) ?? 0
            seconds -= Double(h * 3_600 + m * 60) * (b[i] == 43 ? 1 : -1)
        }
        return Date(timeIntervalSince1970: seconds)
    }

    static func daysFromCivil(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
}

/// Stable, dependency-free 64-bit hash (FNV-1a). Used for file fingerprints and import de-duplication, never for security.
public enum StableHash {
    public static func value<S: Sequence>(_ bytes: S, seed: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 where S.Element == UInt8 {
        var hash = seed
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return hash
    }
    public static func hex(_ text: String) -> String {
        let a = value(text.utf8), b = value(text.utf8, seed: 0x9e37_79b9_7f4a_7c15)
        return String(a, radix: 16) + String(b, radix: 16)
    }
}
