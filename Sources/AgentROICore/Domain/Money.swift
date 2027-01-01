import Foundation

public enum Currency: String, Codable, Sendable, CaseIterable, Identifiable {
    case inr = "INR", usd = "USD"
    public var id: String { rawValue }
    public var symbol: String { self == .inr ? "₹" : "$" }
}

public struct Money: Hashable, Codable, Sendable {
    public var amount: Decimal
    public var currency: Currency
    public init(_ amount: Decimal, _ currency: Currency) { self.amount = amount; self.currency = currency }
    public static func inr(_ amount: Decimal) -> Money { Money(amount, .inr) }
    public static func usd(_ amount: Decimal) -> Money { Money(amount, .usd) }
    public var formatted: String {
        currency == .inr ? INRFormat.string(amount, fraction: amount.isWhole ? 0 : 2) : USDFormat.string(amount)
    }
}

public extension Decimal {
    func rounded(_ scale: Int = 2, _ mode: NSDecimalNumber.RoundingMode = .plain) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, scale, mode)
        return result
    }
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
    var isWhole: Bool { rounded(0) == self }

    /// Parses human-formatted amounts such as "₹1,23,456.50", "$ 20", "1 950". Returns nil for anything that is not a number.
    init?(price text: String) {
        let kept = text.filter { !$0.isWhitespace && $0 != "," && $0 != "₹" && $0 != "$" && $0 != "\u{a0}" }
        guard !kept.isEmpty, kept.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }),
              kept.contains(where: \.isNumber), let value = Decimal(string: kept, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        self = value
    }
}

/// Deterministic Indian numbering (12,34,567) that does not depend on the Mac's region setting.
public enum INRFormat {
    public static func group(_ digits: String) -> String {
        guard digits.count > 3 else { return digits }
        let tail = digits.suffix(3)
        var head = digits.dropLast(3), groups: [Substring] = []
        while head.count > 2 { groups.insert(head.suffix(2), at: 0); head = head.dropLast(2) }
        if !head.isEmpty { groups.insert(head, at: 0) }
        return groups.joined(separator: ",") + "," + tail
    }

    public static func string(_ value: Decimal, fraction: Int = 0, symbol: Bool = true) -> String {
        let (sign, whole, part) = Digits.split(value, fraction: fraction)
        return sign + (symbol ? "₹" : "") + group(whole) + part
    }

    public static func compact(_ value: Decimal) -> String {
        let magnitude = abs(value.double), sign = value < 0 ? "−" : ""
        switch magnitude {
        case 10_000_000...: return sign + "₹" + Digits.trim(magnitude / 10_000_000) + "Cr"
        case 100_000...: return sign + "₹" + Digits.trim(magnitude / 100_000) + "L"
        case 10_000...: return sign + "₹" + Digits.trim(magnitude / 1_000) + "K"
        default: return string(value)
        }
    }
}

public enum USDFormat {
    public static func string(_ value: Decimal, fraction: Int? = nil) -> String {
        let (sign, whole, part) = Digits.split(value, fraction: fraction ?? (value.isWhole ? 0 : 2))
        var out = "", count = 0
        for ch in whole.reversed() { if count > 0, count % 3 == 0 { out.append(",") }; out.append(ch); count += 1 }
        return sign + "$" + String(out.reversed()) + part
    }
}

enum Digits {
    static func split(_ value: Decimal, fraction: Int) -> (sign: String, whole: String, part: String) {
        let rounded = value.rounded(fraction)
        let text = NSDecimalNumber(decimal: abs(rounded)).stringValue
        let pieces = text.split(separator: ".", maxSplits: 1)
        let whole = pieces.first.map(String.init) ?? "0"
        guard fraction > 0 else { return (rounded < 0 ? "−" : "", whole, "") }
        let decimals = pieces.count > 1 ? String(pieces[1]) : ""
        return (rounded < 0 ? "−" : "", whole, "." + decimals.padding(toLength: fraction, withPad: "0", startingAt: 0))
    }
    static func trim(_ value: Double) -> String {
        let text = String(format: value >= 100 ? "%.0f" : value >= 10 ? "%.1f" : "%.2f", value)
        guard text.contains(".") else { return text }
        var out = Substring(text)
        while out.hasSuffix("0") { out = out.dropLast() }
        if out.hasSuffix(".") { out = out.dropLast() }
        return String(out)
    }
}

public enum TokenFormat {
    public static func string(_ count: Int) -> String {
        let value = Double(count)
        switch abs(value) {
        case 1_000_000_000...: return Digits.trim(value / 1_000_000_000) + "B"
        case 1_000_000...: return Digits.trim(value / 1_000_000) + "M"
        case 1_000...: return Digits.trim(value / 1_000) + "K"
        default: return String(count)
        }
    }
}

/// Reads amounts the way people type them: "₹4,300", "4300.50", "$ 20", "1,00,000".
public enum AmountText {
    public static func parse(_ text: String) -> Decimal? {
        let cleaned = text.filter { !$0.isWhitespace && !",₹$%".contains($0) }
        guard !cleaned.isEmpty, cleaned.count <= 15, cleaned.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), cleaned.filter({ $0 == "." }).count <= 1, cleaned != "." else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
    /// Grouped the Indian way, with paise only when there are any.
    public static func string(_ value: Decimal?) -> String {
        guard let value else { return "" }
        let whole = value.rounded(0) == value
        return whole ? INRFormat.string(value, symbol: false) : INRFormat.string(value, fraction: 2, symbol: false)
    }
}
