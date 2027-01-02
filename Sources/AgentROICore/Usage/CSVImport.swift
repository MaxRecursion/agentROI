import Foundation

public struct CSVTable: Sendable {
    public var headers: [String]
    public var rows: [[String]]

    /// RFC 4180: quoted fields, doubled quotes, embedded newlines, CRLF and a UTF-8 BOM.
    public init?(_ text: String) {
        var records: [[String]] = [], record: [String] = [], field = "", quoted = false
        var iterator = text.unicodeScalars.makeIterator(), pending: Unicode.Scalar?
        func endRecord() {
            record.append(field); field = ""
            if record.contains(where: { !$0.isEmpty }) { records.append(record) }
            record = []
        }
        while let ch = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if ch == "\"" {
                    if let next = iterator.next() { if next == "\"" { field.append("\"") } else { quoted = false; pending = next } } else { quoted = false }
                } else { field.unicodeScalars.append(ch) }
            } else if ch == "\"" && field.isEmpty { quoted = true }
            else if ch == "," { record.append(field); field = "" }
            else if ch == "\n" { endRecord() }
            else if ch != "\r" && ch != "\u{feff}" { field.unicodeScalars.append(ch) }
        }
        if !field.isEmpty || !record.isEmpty { endRecord() }
        guard let head = records.first, head.count > 1 else { return nil }
        headers = head.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        rows = Array(records.dropFirst())
    }
    func column(_ names: [String]) -> Int? { names.lazy.compactMap { headers.firstIndex(of: $0) }.first }
}

public struct CSVImportResult: Sendable {
    public var provider: ProviderID
    public var events: [UsageEvent] = []
    public var skippedRows = 0
    /// Rows whose parts don't add up to the export's own total column.
    public var checksumMismatches = 0
    public var notes: [String] = []
}

public enum CSVImportError: Error, Equatable, LocalizedError {
    case notCSV, unrecognised([String])
    public var errorDescription: String? {
        switch self {
        case .notCSV: "This file isn't a readable CSV."
        case .unrecognised(let headers): "These columns don't match a Cursor or GitHub usage export: \(headers.prefix(6).joined(separator: ", "))."
        }
    }
}

public enum UsageCSVImporter {
    public static func parse(_ text: String) throws -> CSVImportResult {
        guard let table = CSVTable(text) else { throw CSVImportError.notCSV }
        if table.column(["applied_cost_per_quantity"]) != nil || (table.column(["sku"]) != nil && table.column(["net_amount"]) != nil) { return copilot(table) }
        if table.column(["date", "timestamp"]) != nil, table.column(["model"]) != nil,
           table.column(["total tokens", "tokens", "output tokens", "cost"]) != nil { return cursor(table) }
        throw CSVImportError.unrecognised(table.headers)
    }

    /// Identical rows get a running number, so importing overlapping exports never duplicates or drops anything.
    private struct RowIDs {
        var seen: [String: Int] = [:]
        mutating func next(_ prefix: String, _ parts: [String]) -> String {
            let hash = StableHash.hex(parts.joined(separator: "\u{1f}"))
            let n = seen[hash, default: 0]; seen[hash] = n + 1
            return "\(prefix)|\(hash)|\(n)"
        }
    }
    private static func cell(_ row: [String], _ index: Int?) -> String { index.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespaces) : nil } ?? "" }
    private static func integer(_ text: String) -> Int? { Decimal(price: text).map { NSDecimalNumber(decimal: $0).intValue } }

    private static func cursor(_ table: CSVTable) -> CSVImportResult {
        var result = CSVImportResult(provider: .cursor), ids = RowIDs()
        let date = table.column(["date", "timestamp"]), model = table.column(["model"]), kind = table.column(["kind", "type"])
        // Cursor splits prompt tokens in two disjoint columns: those written to cache and those that were not.
        let write = table.column(["input (w/ cache write)", "cache write"]), plain = table.column(["input (w/o cache write)", "input tokens", "input"])
        let read = table.column(["cache read", "cache read tokens"]), output = table.column(["output tokens", "output"])
        let total = table.column(["total tokens", "tokens"]), cost = table.column(["cost", "cost ($)", "cost to you"])
        for row in table.rows {
            guard let when = Timestamp.parse(cell(row, date)) else { result.skippedRows += 1; continue }
            let counts = [plain, output, write, read].map { integer(cell(row, $0)) }
            var tokens: TokenCounts?
            if counts.contains(where: { $0 != nil }) {
                tokens = TokenCounts(input: counts[0] ?? 0, output: counts[1] ?? 0, cacheWrite5m: counts[2] ?? 0, cacheRead: counts[3] ?? 0)
                if let stated = integer(cell(row, total)), stated != tokens!.total { result.checksumMismatches += 1 }
            }
            let kindText = cell(row, kind).lowercased(), costText = cell(row, cost)
            let isIncluded = costText.lowercased() == "included" || kindText.contains("included") || kindText.contains("not charged") || kindText.contains("no charge")
            let billed: Decimal? = isIncluded ? 0 : Decimal(price: costText)
            let modelName = cell(row, model)
            result.events.append(UsageEvent(id: ids.next("cursor", [cell(row, date), modelName, kindText, cell(row, write), cell(row, plain), cell(row, read), cell(row, output), cell(row, total)]),
                                            provider: .cursor, source: .cursorCSV, timestamp: when, model: modelName.isEmpty ? nil : ModelKey.canonical(modelName),
                                            tokens: tokens, billedUSD: billed))
        }
        if tokensMissing(result) { result.notes.append("This export has no per-type token columns, so token totals stay unknown.") }
        if result.checksumMismatches > 0 { result.notes.append("\(result.checksumMismatches) rows don't add up to their own total. Cursor's column values were kept as exported.") }
        return result
    }
    private static func tokensMissing(_ result: CSVImportResult) -> Bool { !result.events.isEmpty && result.events.allSatisfy { $0.tokens == nil } }

    private static func copilot(_ table: CSVTable) -> CSVImportResult {
        var result = CSVImportResult(provider: .copilot)
        let c = { (name: String) in table.column([name]) }
        let date = c("date"), sku = c("sku"), model = c("model"), product = c("product"), quantity = c("quantity"), net = c("net_amount")
        let input = c("input"), output = c("output"), read = c("cache_read"), write = c("cache_write")
        var merged: [String: UsageEvent] = [:]
        for row in table.rows {
            guard let when = Timestamp.parse(cell(row, date)) else { result.skippedRows += 1; continue }
            guard (cell(row, product) + cell(row, sku)).lowercased().contains("copilot") else { continue }   // Other GitHub products share the report.
            let modelName = cell(row, model), day = LocalClock.utc.format(when, "yyyy-MM-dd")
            let hasTokens = !cell(row, input).isEmpty || !cell(row, output).isEmpty
            // Same key as the API, so a CSV and an API sync of one day reconcile instead of adding up.
            let id = "copilot|\(day)|\(cell(row, sku))|\(modelName)"
            var event = UsageEvent(id: id, provider: .copilot, source: .copilotCSV, timestamp: when, model: modelName.isEmpty ? nil : ModelKey.canonical(modelName),
                                   tokens: hasTokens ? TokenCounts(input: integer(cell(row, input)) ?? 0, output: integer(cell(row, output)) ?? 0,
                                                                   cacheWrite5m: integer(cell(row, write)) ?? 0, cacheRead: integer(cell(row, read)) ?? 0) : nil,
                                   credits: Decimal(price: cell(row, quantity)), billedUSD: Decimal(price: cell(row, net)), isDaily: true)
            if let earlier = merged[id] {
                event.credits = add(earlier.credits, event.credits); event.billedUSD = add(earlier.billedUSD, event.billedUSD)
                if let a = earlier.tokens { event.tokens = a + (event.tokens ?? .init()) }
            }
            merged[id] = event
        }
        result.events = merged.values.sorted { $0.id < $1.id }
        return result
    }
    private static func add(_ a: Decimal?, _ b: Decimal?) -> Decimal? { a == nil && b == nil ? nil : (a ?? 0) + (b ?? 0) }
}
