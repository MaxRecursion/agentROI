import Foundation
@testable import AgentROICore

func date(_ text: String) -> Date { Timestamp.parse(text)! }
func d(_ text: String) -> Decimal { Decimal(string: text)! }

/// Serves canned pages. Anything not listed fails like a lost connection.
struct FakeTransport: HTTPTransport {
    var pages: [String: (Int, String)] = [:]
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let key = pages.keys.filter { request.url.absoluteString.hasPrefix($0) }.max { $0.count < $1.count }
        guard let key, let page = pages[key] else { throw URLError(.notConnectedToInternet) }
        return HTTPResponse(status: page.0, body: Data(page.1.utf8))
    }
}

final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("agentroi-test-" + UUID().uuidString)
    init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func write(_ text: String, to path: String) {
        let file = url.appendingPathComponent(path)
        try! FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: file)
    }
    func append(_ text: String, to path: String) {
        let handle = try! FileHandle(forWritingTo: url.appendingPathComponent(path)); handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try! handle.close()
    }
    func read(_ path: String) -> String? { (try? Data(contentsOf: url.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) } }
}

enum Fixture {
    static let now = date("2026-12-20T06:30:00Z")   // noon in India
    static let policy = CostPolicy(rate: ExchangeRate(inrPerUSD: 90, date: date("2026-12-19"), source: "test"))

    static func subscription(_ provider: ProviderID, _ price: Decimal, plan: String? = nil, sponsor: Sponsor = .personal) -> Subscription {
        Subscription(provider: provider, name: provider.rawValue, planID: plan, sponsor: sponsor, price: .inr(price), tax: .inclusive, createdAt: date("2026-01-01"))
    }
    /// One million input tokens a day cost `perDay` dollars at the test price table.
    static func events(_ provider: ProviderID, days: Int, perDay: Int = 1, model: String = "m", skippingLast skip: Int = 0) -> [UsageEvent] {
        (skip..<days).map { UsageEvent(id: "\(provider.rawValue)-\($0)", provider: provider, source: .demo, timestamp: now.addingTimeInterval(-Double($0) * 86_400), model: model, sessionID: "s\($0)", tokens: TokenCounts(input: perDay * 1_000_000)) }
    }
    static func plan(_ id: String, _ provider: ProviderID = "acme", price: Decimal = 3_499, _ allowance: Allowance = .metered(usd: 40, table: .copilot, overage: true), facts: [Capability: CapabilityFact]? = nil, legacy: String? = nil) -> Plan {
        Plan(id: id, provider: provider, name: id, prices: [ListPrice(.inr(price), tax: .inclusive)], allowance: allowance, allowanceNote: "",
             capabilities: facts ?? Dictionary(uniqueKeysWithValues: Capability.allCases.map { ($0, CapabilityFact(.yes)) }), legacyNote: legacy, sources: [SourceRef("Acme", "https://acme.test")], verifiedAt: now)
    }
    static func catalog(_ plans: [Plan]) -> CatalogState {
        let rate = ModelRate(input: 1, output: 5, cacheRead: d("0.1"), cacheWrite5m: d("1.25"), cacheWrite1h: 2, maxPrompt: nil)
        return CatalogState(plans: plans, tables: PriceTable.ID.allCases.map { PriceTable(id: $0, rates: ["m": [rate]], source: SourceRef("t", "https://t.test"), verifiedAt: now) })
    }
    static func evaluator(_ subscriptions: [Subscription], _ plans: [Plan], events: [UsageEvent], readings: [QuotaReading] = [], coverage: [ProviderID: Coverage] = [:],
                          budget: Decimal = 4_954, requirements: [Capability: Requirement] = [:], excluded: Set<ProviderID> = []) -> Evaluator {
        Evaluator(profile: .build(events: events, readings: readings, coverage: coverage, now: now), catalog: catalog(plans), subscriptions: subscriptions, cost: CostEngine(policy: policy),
                  budget: budget, requirements: requirements, excluded: excluded, readings: readings, now: now)
    }
}
