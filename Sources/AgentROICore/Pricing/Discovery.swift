import Foundation

public struct PricingSource: Codable, Hashable, Sendable, Identifiable {
    public enum Reader: Codable, Hashable, Sendable {
        case anthropicModels, openAIModels, copilotModels, copilotPlans, grokPlans, cursorLegacyPlans, openAIPlans
        case anchored([PlanAnchor])
        /// Any page the person adds: we only notice when its prices change.
        case watch
        /// Official changelog; only entries mentioning one of the keywords are kept (all when empty).
        case feed(keywords: [String])
    }
    public var id: String
    public var provider: ProviderID
    public var title: String
    public var url: URL
    public var reader: Reader
    public var isCustom: Bool
    public init(id: String, provider: ProviderID, title: String, url: URL, reader: Reader, isCustom: Bool = false) {
        self.id = id; self.provider = provider; self.title = title; self.url = url; self.reader = reader; self.isCustom = isCustom
    }
    public var ref: SourceRef { SourceRef(title: title, url: url) }
}

public struct SourceStatus: Codable, Hashable, Sendable {
    public enum Health: String, Codable, Sendable { case never, ok, failed, layoutChanged }
    public var health: Health = .never
    public var lastAttempt: Date?
    public var lastSuccess: Date?
    public var message: String?
    public var fingerprint: String?
    public init() {}
}

public struct SourceOutcome: Sendable {
    public var source: PricingSource
    public var result: Result<Extraction, Error>
    public var checkedAt: Date
    public init(source: PricingSource, result: Result<Extraction, Error>, checkedAt: Date) { self.source = source; self.result = result; self.checkedAt = checkedAt }
}

public enum DiscoveryError: Error, LocalizedError {
    case http(Int)
    public var errorDescription: String? { if case .http(let code) = self { "The page returned status \(code). Last verified values kept." } else { nil } }
}

/// Fetches official pages. Has no opinion about what changed; `CatalogState.apply` decides that.
public struct DiscoveryEngine: Sendable {
    public var transport: HTTPTransport
    public init(transport: HTTPTransport) { self.transport = transport }

    // Some sites only serve full pages to browsers. This identifies nothing about the person.
    static let headers = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                          "Accept-Language": "en-IN,en;q=0.9"]

    public func check(_ sources: [PricingSource], now: Date = Date()) async -> [SourceOutcome] {
        await withTaskGroup(of: SourceOutcome.self) { group in
            var pending = sources.makeIterator(), outcomes: [SourceOutcome] = []
            for _ in 0..<5 { if let source = pending.next() { group.addTask { await fetch(source, now: now) } } }
            while let outcome = await group.next() {
                outcomes.append(outcome)
                if let source = pending.next() { group.addTask { await fetch(source, now: now) } }
            }
            return outcomes.sorted { $0.source.id < $1.source.id }
        }
    }

    func fetch(_ source: PricingSource, now: Date) async -> SourceOutcome {
        do {
            let response = try await transport.send(HTTPRequest(source.url, headers: Self.headers, timeout: 45))
            guard response.status == 200 else { throw DiscoveryError.http(response.status) }
            return SourceOutcome(source: source, result: .success(try Self.extract(source, response.body, now: now)), checkedAt: now)
        } catch { return SourceOutcome(source: source, result: .failure(error), checkedAt: now) }
    }

    public static func extract(_ source: PricingSource, _ data: Data, now: Date) throws -> Extraction {
        let text = String(decoding: data, as: UTF8.self)
        var out = Extraction()
        switch source.reader {
        case .anthropicModels: out.table = try Extractors.anthropicModels(text, source: source.ref, now: now)
        case .openAIModels: out.table = try Extractors.openAIModels(text, source: source.ref, now: now)
        case .copilotModels: out.table = try Extractors.copilotModels(text, source: source.ref, now: now)
        case .copilotPlans: out.plans = try Extractors.copilotPlans(text)
        case .grokPlans: out.plans = try Extractors.grokPlans(text)
        case .cursorLegacyPlans: out.plans = try Extractors.cursorLegacyPlans(text)
        case .openAIPlans: out.plans = try Extractors.openAIPlans(text)
        case .anchored(let anchors): out.plans = try Extractors.anchoredPlans(text, anchors: anchors)
        case .watch: out.fingerprint = try Extractors.priceFingerprint(text)
        case .feed(let keywords):
            out.feed = try Extractors.feed(data, source: source.url).filter { item in
                keywords.isEmpty || keywords.contains { (item.title + " " + item.summary).localizedCaseInsensitiveContains($0) }
            }
        }
        return out
    }
}

/// The local database of plans, model prices, source health and everything that ever changed.
public struct CatalogState: Codable, Sendable {
    public var plans: [Plan]
    public var tables: [PriceTable]
    public var status: [String: SourceStatus] = [:]
    public var history: [PriceRecord]
    public var events: [MarketEvent] = []
    public var customProviders: [ProviderDescriptor] = []
    public var customSources: [PricingSource] = []
    public var lastFullCheck: Date?

    public init(plans: [Plan], tables: [PriceTable]) {
        self.plans = plans; self.tables = tables
        history = plans.flatMap { plan in plan.prices.map { PriceRecord(planID: plan.id, price: $0, observedAt: plan.verifiedAt, source: plan.sources.first?.url, method: .bundled) } }
    }

    public func table(_ id: PriceTable.ID) -> PriceTable? { tables.first { $0.id == id } }
    public func plan(_ id: String?) -> Plan? { plans.first { $0.id == id } }
    public func descriptor(_ id: ProviderID) -> ProviderDescriptor { ProviderRegistry.descriptor(id, custom: customProviders) }
    public var providers: [ProviderDescriptor] { ProviderRegistry.builtIn.filter { $0.id != .other } + customProviders }
    public var sources: [PricingSource] { SeedCatalog.sources + customSources }

    /// Folds one page check in and returns what is new. Failures only ever touch the source's status.
    @discardableResult
    public mutating func apply(_ outcome: SourceOutcome) -> [MarketEvent] {
        let source = outcome.source, now = outcome.checkedAt
        var state = status[source.id] ?? SourceStatus()
        state.lastAttempt = now
        var fresh: [MarketEvent] = []
        let known = Set(events.map(\.id))
        func event(_ kind: MarketEvent.Kind, _ key: String, _ title: String, _ detail: String, planID: String? = nil, url: URL? = nil, date: Date? = nil) {
            let id = "\(source.id)|\(kind.rawValue)|\(key)"
            guard !known.contains(id), !fresh.contains(where: { $0.id == id }) else { return }
            fresh.append(MarketEvent(id: id, kind: kind, provider: source.provider, title: title, detail: detail, url: url ?? source.url, date: date ?? now, detectedAt: now, planID: planID))
        }

        switch outcome.result {
        case .failure(let error):
            state.health = error is ExtractionError ? .layoutChanged : .failed
            state.message = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach the page. Last verified values kept."
        case .success(let extraction):
            state.health = .ok; state.lastSuccess = now; state.message = nil

            for observed in extraction.plans {
                let day = LocalClock.india.format(now, "yyyy-MM-dd")
                if let index = plans.firstIndex(where: { $0.id == observed.planID }) { merge(observed, at: index, source: source, now: now, day: day, event: event) }
                else if let id = observed.planID, let price = observed.prices.first {
                    plans.append(Plan(id: id, provider: source.provider, name: observed.name, prices: observed.prices, allowance: observed.meteredUSD.map { .metered(usd: $0, table: .copilot, overage: true) } ?? .unknown,
                                      allowanceNote: "New plan. Its limits and features haven't been checked yet.", sources: [source.ref], verifiedAt: now))
                    record(id, observed.prices, source, now)
                    let isFree = price.money.amount == 0
                    event(.newPlan, id, isFree ? "\(observed.name) is a new free plan" : "\(observed.name) is now on sale", isFree ? "Listed at no cost." : "Listed at \(price.money.formatted) a \(price.cycle == .monthly ? "month" : "year").", planID: id)
                }
            }
            if !extraction.plans.isEmpty {
                let seen = Set(extraction.plans.compactMap(\.planID))
                for expected in Self.expectedPlans(source, plans) where !seen.contains(expected.id) {
                    if let index = plans.firstIndex(where: { $0.id == expected.id }), plans[index].verification == .verified {
                        plans[index].verification = .ambiguous
                        event(.planMissing, expected.id + "|" + LocalClock.india.format(now, "yyyy-MM"), "\(expected.name) wasn't on its pricing page", "It may have been renamed or withdrawn. The last verified price is kept.", planID: expected.id)
                    }
                }
            }
            if let table = extraction.table { merge(table, source: source, event: event) }
            if let fingerprint = extraction.fingerprint {
                if let old = state.fingerprint, old != fingerprint {
                    event(.needsReview, fingerprint, "Prices changed on \(source.title)", "Was: \(old.prefix(120)). Now: \(fingerprint.prefix(120)).")
                }
                state.fingerprint = fingerprint
            }
            for item in extraction.feed where now.timeIntervalSince(item.date) < 45 * 86_400 {
                event(.news, item.id, item.title, item.summary, url: item.url, date: item.date)
            }
        }
        status[source.id] = state
        events.insert(contentsOf: fresh, at: 0)
        return fresh
    }

    private typealias Emit = (MarketEvent.Kind, _ key: String, _ title: String, _ detail: String, _ planID: String?, _ url: URL?, _ date: Date?) -> Void

    private mutating func merge(_ observed: ObservedPlan, at index: Int, source: PricingSource, now: Date, day: String, event: Emit) {
        var plan = plans[index], isTrusted = true
        for price in observed.prices {
            guard let existing = plan.prices.firstIndex(where: { $0.money.currency == price.money.currency && $0.cycle == price.cycle }) else {
                plan.prices.append(price); record(plan.id, [price], source, now)
                continue
            }
            let old = plan.prices[existing].money.amount, new = price.money.amount
            guard old != new else { continue }
            // A misread page tends to be wildly off. Anything beyond a 4x move waits for a person.
            guard old > 0, new > 0, new < old * 4, new * 4 > old else {
                isTrusted = false
                event(.needsReview, "\(plan.id)|\(new)", "Check the price of \(plan.name)", "The page appears to say \(price.money.formatted), against \(plan.prices[existing].money.formatted) before. Nothing was changed.", plan.id, nil, nil)
                continue
            }
            let was = plan.prices[existing].money.formatted
            plan.prices[existing].money = price.money
            record(plan.id, [plan.prices[existing]], source, now)
            event(new < old ? .priceDrop : .priceRise, "\(plan.id)|\(price.cycle.rawValue)|\(new)|\(day)", "\(plan.name) \(new < old ? "dropped" : "rose") to \(price.money.formatted)",
                  "Was \(was) per \(price.cycle == .monthly ? "month" : "year").", plan.id, nil, nil)
        }
        if let metered = observed.meteredUSD, case .metered(let old, let table, let overage) = plan.allowance, old != metered {
            plan.allowance = .metered(usd: metered, table: table, overage: overage)
            plan.allowanceNote = "\(INRFormat.string(metered * 100, symbol: false)) AI credits a month, worth \(USDFormat.string(metered)) at published token prices"
            event(.allowanceChange, "\(plan.id)|\(metered)", "\(plan.name) now includes \(USDFormat.string(metered)) of usage", "Was \(USDFormat.string(old)) a month.", plan.id, nil, nil)
        }
        if isTrusted { plan.verifiedAt = now; plan.verification = .verified } else { plan.verification = .ambiguous }
        plans[index] = plan
    }

    private mutating func merge(_ table: PriceTable, source: PricingSource, event: Emit) {
        if let old = self.table(table.id) {
            for (model, rates) in table.rates.sorted(by: { $0.key < $1.key }) {
                guard let previous = old.rates[model] else {
                    event(.newModel, model, "\(ModelKey.display(model)) is available", "\(USDFormat.string(rates[0].input)) in and \(USDFormat.string(rates[0].output)) out per million tokens.", nil, nil, nil); continue
                }
                if let a = previous.first, let b = rates.first, a.input != b.input || a.output != b.output {
                    event(.modelPriceChange, "\(model)|\(b.input)|\(b.output)", "\(ModelKey.display(model)) token prices changed",
                          "Now \(USDFormat.string(b.input)) in and \(USDFormat.string(b.output)) out per million tokens. Was \(USDFormat.string(a.input)) and \(USDFormat.string(a.output)).", nil, nil, nil)
                }
            }
        }
        tables.removeAll { $0.id == table.id }; tables.append(table)
    }

    private mutating func record(_ planID: String, _ prices: [ListPrice], _ source: PricingSource, _ now: Date) {
        history += prices.map { PriceRecord(planID: planID, price: $0, observedAt: now, source: source.url, method: .live) }
    }

    private static func expectedPlans(_ source: PricingSource, _ plans: [Plan]) -> [Plan] {
        switch source.reader {
        case .copilotPlans: plans.filter { $0.provider == .copilot && !$0.isFree }
        case .grokPlans: plans.filter { $0.id.hasPrefix("grok.") }
        case .cursorLegacyPlans: plans.filter { $0.id.hasPrefix("cursor.") }
        case .openAIPlans: plans.filter { $0.provider == .openAI && !$0.isFree }
        case .anchored(let anchors): plans.filter { plan in anchors.contains { $0.planID == plan.id } }
        default: []
        }
    }

    public mutating func setCheckoutPrice(_ price: ListPrice?, for planID: String, now: Date) {
        guard let index = plans.firstIndex(where: { $0.id == planID }) else { return }
        plans[index].checkoutPrice = price
        if let price { history.append(PriceRecord(planID: planID, price: price, observedAt: now, source: nil, method: .manual)) }
    }

    /// Bundled plans added in an app update appear without disturbing anything learned since.
    public mutating func adoptNewSeeds(_ seed: CatalogState) {
        for plan in seed.plans where !plans.contains(where: { $0.id == plan.id }) { plans.append(plan); history += seed.history.filter { $0.planID == plan.id } }
        for table in seed.tables where self.table(table.id) == nil { tables.append(table) }
    }
}

public enum FXClient {
    public static let source = "European Central Bank reference rate via frankfurter.dev"
    public static func latest(transport: HTTPTransport) async throws -> ExchangeRate {
        struct Reply: Decodable { let date: String; let rates: [String: Decimal] }
        let response = try await transport.send(HTTPRequest(URL(string: "https://api.frankfurter.dev/v1/latest?base=USD&symbols=INR")!))
        guard response.status == 200 else { throw DiscoveryError.http(response.status) }
        let reply = try JSONDecoder().decode(Reply.self, from: response.body)
        // A rate outside this band means a bad reply, not a currency move.
        guard let rate = reply.rates["INR"], rate > 40, rate < 250, let date = Timestamp.parse(reply.date) else { throw ExtractionError.structureChanged("unexpected exchange rate") }
        return ExchangeRate(inrPerUSD: rate, date: date, source: source)
    }
}
