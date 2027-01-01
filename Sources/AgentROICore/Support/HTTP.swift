import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Sendable {
    public var url: URL
    public var headers: [String: String]
    public var timeout: TimeInterval
    public init(_ url: URL, headers: [String: String] = [:], timeout: TimeInterval = 30) { self.url = url; self.headers = headers; self.timeout = timeout }
}
public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data
    public init(status: Int, body: Data) { self.status = status; self.body = body }
    public var text: String { String(decoding: body, as: UTF8.self) }
}
public protocol HTTPTransport: Sendable { func send(_ request: HTTPRequest) async throws -> HTTPResponse }

/// Ephemeral session: no cookies, no cache, nothing that could identify the person beyond the request itself.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration: configuration)
    }
    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var native = URLRequest(url: request.url, timeoutInterval: request.timeout)
        for (name, value) in request.headers { native.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: native)
        return HTTPResponse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }
}
