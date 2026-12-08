import Foundation

/// One request to a hub, as `Api` makes it.
public struct HTTPRequest: Sendable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    public var timeout: TimeInterval
    /// The most bytes of the answer's body that are read; what follows is dropped unread.
    public var maxBody: Int

    public init(method: String, url: URL, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 40, maxBody: Int) {
        self.method = method; self.url = url; self.headers = headers; self.body = body; self.timeout = timeout; self.maxBody = maxBody
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Header names in lower case.
    public var headers: [String: String]
    public var body: Data
    /// Whether the body was longer than the request's `maxBody` and was cut there.
    public var cut: Bool

    public init(status: Int, headers: [String: String] = [:], body: Data = Data(), cut: Bool = false) {
        self.status = status; self.headers = headers; self.body = body; self.cut = cut
    }
}

/// How a request reaches a hub. The one real implementation is `URLSessionTransport`; the app's
/// fixture and the tests' recorders are the others. No answer at all is `ApiError(0, "offline")`.
public protocol Transport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}
