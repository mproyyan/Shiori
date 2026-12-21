import Foundation

/// Represents a single page within a chapter.
public struct Page: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int { index }
    public let index: Int
    public let imageURL: String?
    public let pageURL: String?
    public let headers: [String: String]

    public init(
        index: Int,
        imageURL: String? = nil,
        pageURL: String? = nil,
        headers: [String: String] = [:]
    ) {
        self.index = index
        self.imageURL = imageURL
        self.pageURL = pageURL
        self.headers = headers
    }
}
