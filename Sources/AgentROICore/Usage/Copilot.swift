import Foundation

/// GET /users/{username}/settings/billing/ai_credit/usage (fine-grained token, "Plan" read permission).
public struct CopilotUsageReport: Decodable, Sendable {
    public struct Period: Decodable, Sendable { public let year: Int; public let month: Int?; public let day: Int? }
    public struct Item: Decodable, Sendable {
        public let product: String, sku: String, model: String, unitType: String
        public let pricePerUnit: Decimal, grossQuantity: Decimal, grossAmount: Decimal, discountQuantity: Decimal, discountAmount: Decimal
        public let netQuantity: Decimal, netAmount: Decimal
        // Present for usage on or after 1 December 2026.
        public let tokenInput: Int?, tokenOutput: Int?, tokenCacheRead: Int?, tokenCacheWrite: Int?
    }
    public let timePeriod: Period
    public let user: String
    public let usageItems: [Item]

    public func events(day: Date) -> [UsageEvent] {
        let stamp = LocalClock.utc.format(day, "yyyy-MM-dd")
        return usageItems.map { item in
            let hasTokens = item.tokenInput != nil || item.tokenOutput != nil
            return UsageEvent(id: "copilot|\(stamp)|\(item.sku)|\(item.model)", provider: .copilot, source: .copilotAPI, timestamp: day,
                              model: ModelKey.canonical(item.model),
                              tokens: hasTokens ? TokenCounts(input: item.tokenInput ?? 0, output: item.tokenOutput ?? 0,
                                                              cacheWrite5m: item.tokenCacheWrite ?? 0, cacheRead: item.tokenCacheRead ?? 0) : nil,
                              credits: item.grossQuantity, billedUSD: item.netAmount, isDaily: true)
        }
    }
}

public enum CopilotError: Error, Equatable, LocalizedError {
    case badToken, missingPermission, notFound, server(Int), unreadable
    public var errorDescription: String? {
        switch self {
        case .badToken: "GitHub rejected the token. Create a new fine-grained token and paste it again."
        case .missingPermission: "The token can't read billing. Edit it on GitHub and set Account permissions → Plan to Read-only."
        case .notFound: "GitHub has no personal Copilot billing for this account. If your employer pays for Copilot, import its AI usage report instead."
        case .server(let code): "GitHub returned an error (\(code)). The last synced data is still shown."
        case .unreadable: "GitHub's reply wasn't in the documented format. The last synced data is still shown."
        }
    }
}

public struct CopilotClient: Sendable {
    public struct Sync: Sendable { public var login: String; public var events: [UsageEvent]; public var daysSynced: [Date] }
    public var transport: HTTPTransport
    public init(transport: HTTPTransport) { self.transport = transport }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], token: String) async throws -> T {
        var parts = URLComponents(string: "https://api.github.com" + path)!
        if !query.isEmpty { parts.queryItems = query }
        let response = try await transport.send(HTTPRequest(parts.url!, headers: [
            "Accept": "application/vnd.github+json", "Authorization": "Bearer \(token)",
            "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "AgentROI",
        ]))
        switch response.status {
        case 200: break
        case 401: throw CopilotError.badToken
        case 403: throw CopilotError.missingPermission
        case 404: throw CopilotError.notFound
        default: throw CopilotError.server(response.status)
        }
        guard let value = try? JSONDecoder().decode(T.self, from: response.body) else { throw CopilotError.unreadable }
        return value
    }

    /// Fetches per-day usage. The first sync covers 30 days; later ones only re-read days that can still change.
    public func sync(token: String, lastSyncedDay: Date?, now: Date) async throws -> Sync {
        struct User: Decodable { let login: String }
        let user: User = try await get("/user", token: token)
        let clock = LocalClock.utc, today = clock.dayIndex(now)
        let first = max(today - 30, lastSyncedDay.map { clock.dayIndex($0) - 2 } ?? today - 30)
        var events: [UsageEvent] = [], days: [Date] = []
        for index in first...today {
            let day = clock.startOfDay(index), parts = clock.calendar.dateComponents([.year, .month, .day], from: day)
            let query = [("year", parts.year), ("month", parts.month), ("day", parts.day)].map { URLQueryItem(name: $0.0, value: String($0.1 ?? 0)) }
            let report: CopilotUsageReport = try await get("/users/\(user.login)/settings/billing/ai_credit/usage", query: query, token: token)
            events += report.events(day: day); days.append(day)
        }
        return Sync(login: user.login, events: events, daysSynced: days)
    }
}
