import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// What one official page said, before it is compared with what we already knew.
public struct ObservedPlan: Hashable, Sendable {
    public var planID: String?
    public var name: String
    public var prices: [ListPrice]
    public var meteredUSD: Decimal?
    public init(planID: String?, name: String, prices: [ListPrice], meteredUSD: Decimal? = nil) {
        self.planID = planID; self.name = name; self.prices = prices; self.meteredUSD = meteredUSD
    }
}
public struct FeedItem: Hashable, Sendable { public var id: String, title: String, summary: String, url: URL?, date: Date }

public struct Extraction: Sendable {
    public var plans: [ObservedPlan] = []
    public var table: PriceTable?
    public var feed: [FeedItem] = []
    public var fingerprint: String?
}
public enum ExtractionError: Error, Equatable, LocalizedError {
    case structureChanged(String)
    public var errorDescription: String? { if case .structureChanged(let what) = self { "The page layout changed: \(what). Last verified values kept." } else { nil } }
}

/// How to find one plan's price in a page's visible text.
public struct PlanAnchor: Codable, Hashable, Sendable {
    public var planID: String, name: String
    /// A line equal to this, followed shortly by a price.
    public var heading: String?
    /// Or a single line that contains this text and the price.
    public var phrase: String?
    public init(_ planID: String, _ name: String, heading: String? = nil, phrase: String? = nil) { self.planID = planID; self.name = name; self.heading = heading; self.phrase = phrase }
}

public enum PriceText {
    /// Every amount with a currency sign, in order, with its position.
    public static func amounts(in text: String) -> [(money: Money, range: Range<String.Index>)] {
        var found: [(Money, Range<String.Index>)] = [], i = text.startIndex
        while i < text.endIndex {
            guard text[i] == "$" || text[i] == "₹" else { i = text.index(after: i); continue }
            let currency: Currency = text[i] == "₹" ? .inr : .usd
            var j = text.index(after: i), digits = ""
            while j < text.endIndex, text[j] == " " { j = text.index(after: j) }
            while j < text.endIndex, text[j].isASCII, text[j].isNumber || text[j] == "," || text[j] == "." { digits.append(text[j]); j = text.index(after: j) }
            while let last = digits.last, last == "," || last == "." { digits.removeLast() }
            if let value = Decimal(price: digits) { found.append((Money(value, currency), i..<j)) }
            i = j > i ? j : text.index(after: i)
        }
        return found
    }
    static func amount(before phrase: String, in text: String) -> Money? {
        guard let hit = text.range(of: phrase, options: .caseInsensitive) else { return nil }
        return amounts(in: text).last { $0.range.upperBound <= hit.lowerBound }?.money
    }
}

public enum HTMLText {
    private static let blocks: Set<String> = ["p", "div", "li", "h1", "h2", "h3", "h4", "h5", "tr", "br", "section", "td", "th"]
    private static let hidden: Set<String> = ["script", "style", "noscript", "svg", "template"]

    /// Visible text, one line per block element.
    public static func lines(_ html: String) -> [String] {
        let b = Array(html.utf8)
        var out: [UInt8] = [], i = 0, hiddenDepth = 0
        out.reserveCapacity(b.count / 4)
        while i < b.count {
            guard b[i] == 60 else { if hiddenDepth == 0 { out.append(b[i]) }; i += 1; continue }
            if b[i...].starts(with: "<!--".utf8) {
                i += 4
                while i < b.count, !b[i...].starts(with: "-->".utf8) { i += 1 }
                i += 3; continue
            }
            var j = i + 1
            let closing = j < b.count && b[j] == 47
            if closing { j += 1 }
            var name = ""
            while j < b.count, (b[j] | 32 >= 97 && b[j] | 32 <= 122) || (48...57).contains(b[j]) { name.append(Character(UnicodeScalar(b[j] | 32 >= 97 && b[j] > 57 ? b[j] | 32 : b[j]))); j += 1 }
            guard !name.isEmpty || (j < b.count && b[j] == 33) else { if hiddenDepth == 0 { out.append(60) }; i += 1; continue }
            var quote: UInt8?, selfClosing = false
            while j < b.count {
                if let q = quote { if b[j] == q { quote = nil } } else if b[j] == 34 || b[j] == 39 { quote = b[j] } else if b[j] == 62 { selfClosing = b[j - 1] == 47; break }
                j += 1
            }
            if !closing, name == "script" || name == "style" {
                // Raw text: a "<" in JavaScript isn't a tag, so jump straight to the matching end tag.
                let end = Array("</\(name)".utf8)
                i = j + 1
                while i < b.count, !(b[i] == 60 && b[i...].prefix(end.count).map { $0 >= 65 && $0 <= 90 ? $0 | 32 : $0 } == end) { i += 1 }
                while i < b.count, b[i] != 62 { i += 1 }
                i += 1; continue
            }
            if hidden.contains(name) { if closing { hiddenDepth = max(0, hiddenDepth - 1) } else if !selfClosing { hiddenDepth += 1 } }
            else if hiddenDepth == 0, blocks.contains(name), !closing { out.append(10) }
            i = j + 1
        }
        return decodeEntities(String(decoding: out, as: UTF8.self)).split(separator: "\n").map {
            $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }.filter { !$0.isEmpty }
    }

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = "", rest = Substring(text)
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—", "rsquo": "’", "times": "×"]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]; rest = rest[amp...]
            guard let end = rest.prefix(10).firstIndex(of: ";") else { out.append("&"); rest = rest.dropFirst(); continue }
            let body = rest[rest.index(after: rest.startIndex)..<end]
            if let value = named[String(body)] { out += value }
            else if body.hasPrefix("#x"), let code = UInt32(body.dropFirst(2), radix: 16), let scalar = UnicodeScalar(code) { out.unicodeScalars.append(scalar) }
            else if body.hasPrefix("#"), let code = UInt32(body.dropFirst()), let scalar = UnicodeScalar(code) { out.unicodeScalars.append(scalar) }
            else { out += rest[...end] }
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }
}

public struct MarkdownTable: Sendable {
    public var headers: [String]
    public var rows: [[String]]

    public static func all(in text: String) -> [MarkdownTable] {
        var tables: [MarkdownTable] = [], block: [[String]] = []
        func flush() {
            if block.count >= 2, block[1].allSatisfy({ !$0.isEmpty && $0.allSatisfy { ":- ".contains($0) } }) {
                tables.append(MarkdownTable(headers: block[0].map { $0.lowercased() }, rows: block.dropFirst(2).filter { $0.contains { !$0.isEmpty } }))
            }
            block = []
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("|") else { flush(); continue }
            block.append(line.dropFirst().split(separator: "|", omittingEmptySubsequences: false).dropLast(line.hasSuffix("|") ? 1 : 0).map { clean(String($0)) })
        }
        flush()
        return tables
    }
    static func clean(_ cell: String) -> String {
        var text = cell
        text = text.replacingOccurrences(of: #"<sup>.*?</sup>"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        return text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }
    func column(_ needle: String) -> Int? { headers.firstIndex { $0 == needle } ?? headers.firstIndex { $0.contains(needle) } }
    func cell(_ row: [String], _ index: Int?) -> String { index.flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
    static func dollars(_ cell: String) -> Decimal? { PriceText.amounts(in: cell).first { $0.money.currency == .usd }?.money.amount }
}

public enum Extractors {
    static func require(_ condition: Bool, _ what: String) throws { if !condition { throw ExtractionError.structureChanged(what) } }

    // MARK: Model price tables

    public static func anthropicModels(_ text: String, source: SourceRef, now: Date) throws -> PriceTable {
        guard let table = MarkdownTable.all(in: text).first(where: { $0.column("base input") != nil && $0.column("output") != nil }) else {
            throw ExtractionError.structureChanged("no Claude model price table") }
        let input = table.column("base input"), w5 = table.column("5m cache"), w1 = table.column("1h cache"), read = table.column("cache hits"), output = table.column("output")
        var rates: [String: [ModelRate]] = [:]
        for row in table.rows {
            let name = row[0]
            guard let i = MarkdownTable.dollars(table.cell(row, input)), let o = MarkdownTable.dollars(table.cell(row, output)),
                  let r = MarkdownTable.dollars(table.cell(row, read)), let a = MarkdownTable.dollars(table.cell(row, w5)), let b = MarkdownTable.dollars(table.cell(row, w1)) else { continue }
            let limit = name.contains("up to") ? name.split(separator: " ").compactMap { Int($0.filter(\.isNumber)) }.last : nil
            rates[ModelKey.canonical(name), default: []].append(ModelRate(input: i, output: o, cacheRead: r, cacheWrite5m: a, cacheWrite1h: b, maxPrompt: limit))
        }
        try require(rates.count >= 3, "too few Claude models")
        return PriceTable(id: .anthropic, rates: rates, source: source, verifiedAt: now)
    }

    public static func openAIModels(_ text: String, source: SourceRef, now: Date) throws -> PriceTable {
        var rates: [String: [ModelRate]] = [:]
        // The first matching table of each shape is Standard processing; later ones are batch and priority tiers.
        let tables = MarkdownTable.all(in: text)
        if let table = tables.first(where: { $0.column("short context input") != nil }) {
            let c = { (name: String) in table.column(name) }
            for row in table.rows {
                func rate(_ tier: String, max: Int?) -> ModelRate? {
                    guard let i = MarkdownTable.dollars(table.cell(row, c("\(tier) context input"))), let o = MarkdownTable.dollars(table.cell(row, c("\(tier) context output"))) else { return nil }
                    let write = MarkdownTable.dollars(table.cell(row, c("\(tier) context 30m"))) ?? i
                    return ModelRate(input: i, output: o, cacheRead: MarkdownTable.dollars(table.cell(row, c("\(tier) context cached"))) ?? i,
                                     cacheWrite5m: write, cacheWrite1h: MarkdownTable.dollars(table.cell(row, c("\(tier) context 12h"))) ?? write, maxPrompt: max)
                }
                let long = rate("long", max: nil)
                rates[ModelKey.canonical(row[0])] = [rate("short", max: long == nil ? nil : 272_000), long].compactMap { $0 }
            }
        }
        if let table = tables.first(where: { $0.headers.count == 4 && $0.headers[0] == "model" && $0.column("cached input") == 3 }) {
            for row in table.rows where rates[ModelKey.canonical(row[0])] == nil {
                guard let i = MarkdownTable.dollars(table.cell(row, 1)), let o = MarkdownTable.dollars(table.cell(row, 2)) else { continue }
                rates[ModelKey.canonical(row[0])] = [ModelRate(input: i, output: o, cacheRead: MarkdownTable.dollars(table.cell(row, 3)) ?? i, cacheWrite5m: i, cacheWrite1h: i, maxPrompt: nil)]
            }
        }
        rates = rates.filter { !$0.value.isEmpty }
        try require(rates.count >= 3, "no OpenAI model price table")
        return PriceTable(id: .openAI, rates: rates, source: source, verifiedAt: now)
    }

    public static func copilotModels(_ text: String, source: SourceRef, now: Date) throws -> PriceTable {
        var rates: [String: [ModelRate]] = [:]
        for table in MarkdownTable.all(in: text) where table.column("cached input") != nil && table.column("input") != nil {
            let limit = table.column("threshold"), cached = table.column("cached input"), write = table.column("cache write"), output = table.column("output")
            let input = table.headers.firstIndex(of: "input")
            for row in table.rows {
                guard let i = MarkdownTable.dollars(table.cell(row, input)), let o = MarkdownTable.dollars(table.cell(row, output)) else { continue }
                let threshold = table.cell(row, limit)
                let max = threshold.contains("≤") ? Int(threshold.filter(\.isNumber)).map { $0 * 1_000 } : nil
                let w = MarkdownTable.dollars(table.cell(row, write)) ?? i
                rates[ModelKey.canonical(row[0]), default: []].append(ModelRate(input: i, output: o, cacheRead: MarkdownTable.dollars(table.cell(row, cached)) ?? i, cacheWrite5m: w, cacheWrite1h: w, maxPrompt: max))
            }
        }
        try require(rates.count >= 5, "no Copilot model price tables")
        return PriceTable(id: .copilot, rates: rates, source: source, verifiedAt: now)
    }

    // MARK: Plans

    public static func copilotPlans(_ text: String) throws -> [ObservedPlan] {
        guard let table = MarkdownTable.all(in: text).first(where: { $0.column("total monthly ai credits") != nil && $0.column("price per month") != nil }) else {
            throw ExtractionError.structureChanged("no Copilot credit table") }
        let plans: [ObservedPlan] = table.rows.compactMap { row in
            guard let price = MarkdownTable.dollars(table.cell(row, table.column("price per month"))), let credits = Decimal(price: table.cell(row, table.column("total monthly ai credits"))) else { return nil }
            let name = row[0].replacingOccurrences(of: "GitHub ", with: "")
            let slug = name.lowercased().replacingOccurrences(of: "copilot ", with: "").replacingOccurrences(of: "+", with: "-plus")
            return ObservedPlan(planID: "copilot." + slug, name: name, prices: [ListPrice(.usd(price))], meteredUSD: credits / 100)   // 1 credit = $0.01
        }
        try require(!plans.isEmpty, "no Copilot plans")
        return plans
    }

    public static func grokPlans(_ text: String) throws -> [ObservedPlan] {
        guard let table = MarkdownTable.all(in: text).first(where: { $0.headers.first == "plan" && $0.column("monthly") != nil && $0.column("annual") != nil }) else {
            throw ExtractionError.structureChanged("no X Subscription price table") }
        let plans: [ObservedPlan] = table.rows.compactMap { row in
            guard let monthly = MarkdownTable.dollars(table.cell(row, table.column("monthly"))), !row[0].isEmpty else { return nil }
            var prices = [ListPrice(.usd(monthly), tax: .exclusive)]
            if let annual = MarkdownTable.dollars(table.cell(row, table.column("annual"))), annual > 0 { prices.append(ListPrice(.usd(annual), .annual, tax: .exclusive)) }
            return ObservedPlan(planID: "grok." + row[0].lowercased(), name: "Grok " + row[0], prices: prices)
        }
        try require(plans.count >= 3, "too few X Subscription plans")
        return plans
    }

    public static func cursorLegacyPlans(_ text: String) throws -> [ObservedPlan] {
        guard let table = MarkdownTable.all(in: text).first(where: { $0.headers.first == "legacy plan" && $0.column("price") != nil }) else {
            throw ExtractionError.structureChanged("no legacy Cursor plan table") }
        let plans: [ObservedPlan] = table.rows.compactMap { row in
            let name = (row[0].components(separatedBy: "(").first ?? row[0]).trimmingCharacters(in: .whitespaces)
            guard !name.hasPrefix("Teams"), let amount = PriceText.amounts(in: table.cell(row, table.column("price"))).first?.money else { return nil }
            let inclusive = table.cell(row, table.column("price")).lowercased().contains("tax inclusive")
            return ObservedPlan(planID: "cursor." + name.lowercased().replacingOccurrences(of: "+", with: "-plus"), name: "Cursor " + name,
                                prices: [ListPrice(amount, tax: inclusive ? .inclusive : .unspecified)])
        }
        try require(!plans.isEmpty, "no legacy Cursor plans")
        return plans
    }

    /// The Codex pricing page is MDX: `<PricingCard name="Plus" price="$20" ...>`.
    public static func openAIPlans(_ text: String) throws -> [ObservedPlan] {
        var plans: [ObservedPlan] = []
        for card in text.components(separatedBy: "<PricingCard").dropFirst() {
            func attribute(_ name: String) -> String? {
                card.range(of: " \(name)=\"").flatMap { start in card[start.upperBound...].firstIndex(of: "\"").map { String(card[start.upperBound..<$0]) } }
            }
            guard let name = attribute("name"), ["Go", "Plus", "Pro"].contains(name), let price = attribute("price").flatMap(MarkdownTable.dollars) else { continue }
            let body = card.components(separatedBy: "</PricingCard>").first ?? ""
            if name == "Pro", let line = body.split(separator: "\n").first(where: { $0.contains("Plans at") }) {
                plans += PriceText.amounts(in: String(line)).map { ObservedPlan(planID: "openai.pro-\($0.money.amount)", name: "ChatGPT Pro \($0.money.amount)", prices: [ListPrice($0.money)]) }
            } else { plans.append(ObservedPlan(planID: "openai." + name.lowercased(), name: "ChatGPT " + name, prices: [ListPrice(.usd(price))])) }
        }
        try require(plans.contains { $0.planID == "openai.plus" }, "no ChatGPT plan cards")
        return plans
    }

    public static func anchoredPlans(_ html: String, anchors: [PlanAnchor], reach: Int = 5) throws -> [ObservedPlan] {
        let lines = HTMLText.lines(html)
        let plans: [ObservedPlan] = anchors.compactMap { anchor in
            if let phrase = anchor.phrase {
                guard let line = lines.first(where: { $0.localizedCaseInsensitiveContains(phrase) && !PriceText.amounts(in: $0).isEmpty }),
                      let money = PriceText.amounts(in: line).first?.money else { return nil }
                return ObservedPlan(planID: anchor.planID, name: anchor.name, prices: [ListPrice(money)])
            }
            for (index, line) in lines.enumerated() where line.caseInsensitiveCompare(anchor.heading ?? "") == .orderedSame {
                let window = lines[(index + 1)..<min(lines.count, index + 1 + reach)].joined(separator: " ")
                guard let first = PriceText.amounts(in: window).first?.money else { continue }
                // "$17 per month with annual ($200 billed up front). $20 if billed monthly."
                if let monthly = PriceText.amount(before: "if billed monthly", in: window) {
                    let annual = PriceText.amount(before: "billed up front", in: window).map { [ListPrice($0, .annual)] } ?? []
                    return ObservedPlan(planID: anchor.planID, name: anchor.name, prices: [ListPrice(monthly)] + annual)
                }
                return ObservedPlan(planID: anchor.planID, name: anchor.name, prices: [ListPrice(first)])
            }
            return nil
        }
        try require(plans.count * 2 > anchors.count, "only \(plans.count) of \(anchors.count) plans found")
        return plans
    }

    /// For pages without a dedicated reader: remember the set of prices shown and notice when it changes.
    public static func priceFingerprint(_ html: String) throws -> String {
        let amounts = Set(HTMLText.lines(html).flatMap { PriceText.amounts(in: $0).map(\.money.formatted) })
        try require(!amounts.isEmpty, "no readable prices (the page may need a browser)")
        return amounts.sorted().joined(separator: " ")
    }

    // MARK: Release feeds

    public static func feed(_ data: Data, source: URL) throws -> [FeedItem] {
        let text = String(decoding: data.prefix(400), as: UTF8.self)
        if text.contains("<rss") || text.contains("<feed") || text.contains("<?xml") {
            let reader = FeedReader()
            let parser = XMLParser(data: data); parser.delegate = reader
            _ = parser.parse()
            try require(!reader.items.isEmpty, "the feed has no entries")
            return reader.items
        }
        return try datedMarkdown(String(decoding: data, as: UTF8.self), source: source)
    }

    /// Release notes written as "### December 22, 2026" followed by bullets.
    static func datedMarkdown(_ text: String, source: URL) throws -> [FeedItem] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "MMMM d, yyyy"
        var items: [FeedItem] = [], date: Date?
        for line in text.split(separator: "\n") {
            if line.hasPrefix("#") { date = formatter.date(from: line.drop { $0 == "#" || $0 == " " }.trimmingCharacters(in: .whitespaces)) ?? date; continue }
            guard let date, line.hasPrefix("* ") || line.hasPrefix("- ") else { continue }
            let plain = MarkdownTable.clean(String(line.dropFirst(2))).replacingOccurrences(of: "`", with: "")
            let sentence = plain.components(separatedBy: ". ").first ?? plain
            items.append(FeedItem(id: StableHash.hex(source.absoluteString + plain.prefix(160)), title: String(sentence.prefix(180)), summary: String(plain.prefix(400)), url: source, date: date))
        }
        try require(!items.isEmpty, "no dated entries")
        return items
    }

    private final class FeedReader: NSObject, XMLParserDelegate {
        var items: [FeedItem] = []
        private var inItem = false, text = "", fields: [String: String] = [:]
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "item" || name == "entry" { inItem = true; fields = [:] }
            if inItem, name == "link", let href = attributes["href"], attributes["rel"] ?? "alternate" == "alternate" { fields["link"] = href }
            text = ""
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard inItem else { return }
            if name == "item" || name == "entry" {
                inItem = false
                let stamp = fields["pubDate"] ?? fields["published"] ?? fields["updated"] ?? ""
                guard let title = fields["title"], let date = Self.date(stamp) else { return }
                let link = fields["link"], summary = HTMLText.lines(fields["description"] ?? fields["summary"] ?? "").filter { !$0.hasPrefix("{/") }.joined(separator: " ")
                items.append(FeedItem(id: StableHash.hex(fields["guid"] ?? fields["id"] ?? link ?? title), title: HTMLText.decodeEntities(title), summary: String(summary.prefix(400)), url: link.flatMap(URL.init), date: date))
            } else if fields[name] == nil || name != "link" {
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { fields[name] = value }
            }
            text = ""
        }
        private static func date(_ text: String) -> Date? {
            if let iso = Timestamp.parse(text) { return iso }
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            return formatter.date(from: text.replacingOccurrences(of: "GMT", with: "+0000"))
        }
    }
}
