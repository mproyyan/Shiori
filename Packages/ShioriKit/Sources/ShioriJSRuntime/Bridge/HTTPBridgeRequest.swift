import Foundation

/// Serialized HTTP request payload passed from JavaScript to `ShioriHost.http.request`.
public struct HTTPBridgeRequest: Sendable, Equatable, Codable {
    public let method: String?
    public let url: String
    public let headers: [String: String]?
    public let body: String?
    public let timeoutMs: Int?
    public let encoding: String?
    public let followRedirects: Bool?

    public init(
        method: String? = "GET",
        url: String,
        headers: [String: String]? = nil,
        body: String? = nil,
        timeoutMs: Int? = nil,
        encoding: String? = nil,
        followRedirects: Bool? = true
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeoutMs = timeoutMs
        self.encoding = encoding
        self.followRedirects = followRedirects
    }
}
