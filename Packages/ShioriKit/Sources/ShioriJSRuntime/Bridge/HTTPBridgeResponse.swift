import Foundation

/// Standardized HTTP response payload returned to JavaScript from `ShioriHost.http.request`.
public struct HTTPBridgeResponse: Sendable, Equatable, Codable {
    public let status: Int
    public let headers: [String: String]
    public let body: String
    public let finalUrl: String

    public init(
        status: Int,
        headers: [String: String],
        body: String,
        finalUrl: String
    ) {
        self.status = status
        self.headers = headers
        self.body = body
        self.finalUrl = finalUrl
    }
}
