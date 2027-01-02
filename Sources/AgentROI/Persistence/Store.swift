import AgentROICore
import Foundation
import SwiftData

@Model final class UsageRecord {
    @Attribute(.unique) var key: String
    var provider: String
    var source: String
    var timestamp: Date
    var model: String?
    var session: String?
    /// False means the source never reported tokens. The counters below are then meaningless, not zero.
    var hasTokens: Bool
    var input: Int
    var output: Int
    var cacheWrite5m: Int
    var cacheWrite1h: Int
    var cacheRead: Int
    var credits: Decimal?
    var billedUSD: Decimal?
    var isDaily: Bool

    init(_ event: UsageEvent) {
        let tokens = event.tokens ?? TokenCounts()
        key = event.id; provider = event.provider.rawValue; source = event.source.rawValue; timestamp = event.timestamp
        model = event.model; session = event.sessionID; hasTokens = event.tokens != nil
        input = tokens.input; output = tokens.output; cacheWrite5m = tokens.cacheWrite5m; cacheWrite1h = tokens.cacheWrite1h; cacheRead = tokens.cacheRead
        credits = event.credits; billedUSD = event.billedUSD; isDaily = event.isDaily
    }
    var event: UsageEvent? {
        guard let source = UsageSource(rawValue: source) else { return nil }
        return UsageEvent(id: key, provider: ProviderID(rawValue: provider), source: source, timestamp: timestamp, model: model, sessionID: session,
                          tokens: hasTokens ? TokenCounts(input: input, output: output, cacheWrite5m: cacheWrite5m, cacheWrite1h: cacheWrite1h, cacheRead: cacheRead) : nil,
                          credits: credits, billedUSD: billedUSD, isDaily: isDaily)
    }
}

@Model final class LimitRecord {
    @Attribute(.unique) var key: String
    var provider: String
    var minutes: Int
    var usedPercent: Double
    var resetsAt: Date?
    var observedAt: Date

    init(_ reading: QuotaReading) {
        key = reading.id; provider = reading.provider.rawValue; minutes = reading.window.minutes
        usedPercent = reading.usedPercent; resetsAt = reading.resetsAt; observedAt = reading.observedAt
    }
    var reading: QuotaReading {
        QuotaReading(provider: ProviderID(rawValue: provider), window: QuotaWindow(minutes: minutes), usedPercent: usedPercent, resetsAt: resetsAt, observedAt: observedAt)
    }
}

/// Small documents (subscriptions, settings, the plan catalogue) that are always read and written whole.
@Model final class DocumentRecord {
    @Attribute(.unique) var key: String
    var payload: Data
    var updatedAt: Date
    init(key: String, payload: Data) { self.key = key; self.payload = payload; updatedAt = Date() }
}

/// All reads and writes happen on this actor, away from the interface.
@ModelActor actor Store {
    static let folder = Isolation.folder ?? URL.applicationSupportDirectory.appending(path: "AgentROI", directoryHint: .isDirectory)

    /// SwiftData runs the actor on the thread that created it, so it is created away from the main one.
    static func open() async throws -> Store {
        try await Task.detached(priority: .userInitiated) { () throws -> Store in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let configuration = ModelConfiguration("AgentROI", url: folder.appending(path: "AgentROI.store"))
            return Store(modelContainer: try ModelContainer(for: UsageRecord.self, LimitRecord.self, DocumentRecord.self, configurations: configuration))
        }.value
    }

    func events() throws -> [UsageEvent] { try modelContext.fetch(FetchDescriptor<UsageRecord>()).compactMap(\.event) }
    func readings() throws -> [QuotaReading] { try modelContext.fetch(FetchDescriptor<LimitRecord>()).map(\.reading) }

    /// Inserting a record whose key already exists updates it, because the key is unique.
    func save(events: [UsageEvent]) throws {
        for event in events { modelContext.insert(UsageRecord(event)) }
        try modelContext.save()
    }
    func save(readings: [QuotaReading]) throws {
        for reading in readings { modelContext.insert(LimitRecord(reading)) }
        try modelContext.save()
    }
    func deleteUsage(provider: ProviderID) throws {
        let id = provider.rawValue
        try modelContext.delete(model: UsageRecord.self, where: #Predicate<UsageRecord> { $0.provider == id })
        try modelContext.delete(model: LimitRecord.self, where: #Predicate<LimitRecord> { $0.provider == id })
        try modelContext.save()
    }
    func deleteEverything() throws {
        try modelContext.delete(model: UsageRecord.self)
        try modelContext.delete(model: LimitRecord.self)
        try modelContext.delete(model: DocumentRecord.self)
        try modelContext.save()
    }

    func document(_ key: String) throws -> Data? {
        try modelContext.fetch(FetchDescriptor<DocumentRecord>(predicate: #Predicate<DocumentRecord> { $0.key == key })).first?.payload
    }
    func save(_ payload: Data, as key: String) throws {
        modelContext.insert(DocumentRecord(key: key, payload: payload))
        try modelContext.save()
    }
}
