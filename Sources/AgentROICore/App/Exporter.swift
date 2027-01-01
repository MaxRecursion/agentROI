import Foundation

/// Everything the app stores, except credentials, which never leave the Keychain.
public struct ExportBundle: Codable, Sendable {
    public var format = 1
    public var exportedAt: Date
    public var subscriptions: [Subscription]
    public var invoices: [Invoice]
    public var usage: [UsageEvent]
    public var limits: [QuotaReading]
    public var priceHistory: [PriceRecord]
    public var marketEvents: [MarketEvent]
    public var preferences: Preferences
    public init(exportedAt: Date, subscriptions: [Subscription], invoices: [Invoice], usage: [UsageEvent], limits: [QuotaReading], catalog: CatalogState, preferences: Preferences) {
        self.exportedAt = exportedAt; self.subscriptions = subscriptions; self.invoices = invoices; self.usage = usage; self.limits = limits
        priceHistory = catalog.history; marketEvents = catalog.events; self.preferences = preferences
    }
    public func json() throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}

public enum UsageCSV {
    public static func string(_ events: [UsageEvent]) -> String {
        let stamp = ISO8601DateFormatter()
        var lines = ["date,provider,source,model,session,input_tokens,cache_write_5m_tokens,cache_write_1h_tokens,cache_read_tokens,output_tokens,credits,billed_usd"]
        for e in events {
            // Blank means unknown. Zero would claim a measurement that never happened.
            var row: [String] = [stamp.string(from: e.timestamp), e.provider.rawValue, e.source.rawValue, e.model ?? "", e.sessionID ?? ""]
            let t = e.tokens
            let counts: [Int?] = [t?.input, t?.cacheWrite5m, t?.cacheWrite1h, t?.cacheRead, t?.output]
            for count in counts { row.append(count.map { String($0) } ?? "") }
            row.append(e.credits.map { "\($0)" } ?? "")
            row.append(e.billedUSD.map { "\($0)" } ?? "")
            lines.append(row.map(cell).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
    /// Quotes when needed, and defuses text a spreadsheet would run as a formula.
    static func cell(_ raw: String) -> String {
        let text = raw.first.map { "=+-@\t\r".contains($0) && Decimal(string: raw) == nil } == true ? "'" + raw : raw
        return text.contains { ",\"\n\r".contains($0) } ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
    }
}
