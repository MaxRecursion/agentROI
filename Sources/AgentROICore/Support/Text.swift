import Foundation

public enum Phrase {
    /// "A, B and C". `ListFormatter` isn't available in Foundation on every platform the core builds on.
    public static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " and " + last
    }
    public static func count(_ n: Int, _ singular: String, _ plural: String? = nil) -> String { "\(n) \(n == 1 ? singular : plural ?? singular + "s")" }
}
