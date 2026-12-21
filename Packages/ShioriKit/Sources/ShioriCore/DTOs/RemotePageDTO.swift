import Foundation

/// Page descriptor DTO returned by `getPageList` in JS Extension API v1.0.
public struct RemotePageDTO: Sendable, Equatable, Hashable, Codable {
    public let index: Int
    public let imageURL: String?
    public let pageURL: String?
    public let headers: [String: String]?

    public init(
        index: Int,
        imageURL: String? = nil,
        pageURL: String? = nil,
        headers: [String: String]? = nil
    ) {
        self.index = index
        self.imageURL = imageURL
        self.pageURL = pageURL
        self.headers = headers
    }

    private enum CodingKeys: String, CodingKey {
        case index
        case imageURL = "imageUrl"
        case pageURL = "pageUrl"
        case headers
    }
}
