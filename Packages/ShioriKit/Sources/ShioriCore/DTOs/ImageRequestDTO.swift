import Foundation

/// Resolved image fetch instruction returned by `getImageRequest` in JS Extension API v1.0.
public struct ImageRequestDTO: Sendable, Equatable, Hashable, Codable {
    public let url: String
    public let headers: [String: String]

    public init(url: String, headers: [String: String] = [:]) {
        self.url = url
        self.headers = headers
    }
}
