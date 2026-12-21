import Foundation

/// Paginated catalog response envelope returned by JS Extension API v1.0.
public struct MangaPageDTO: Sendable, Equatable, Hashable, Codable {
    public let entries: [RemoteMangaDTO]
    public let hasNextPage: Bool

    public init(entries: [RemoteMangaDTO], hasNextPage: Bool) {
        self.entries = entries
        self.hasNextPage = hasNextPage
    }
}
