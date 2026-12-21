import Foundation

/// Filter criteria for a manga's chapter list.
public struct ChapterFilter: Sendable, Equatable, Hashable, Codable {
    public var showRead: Bool
    public var showUnread: Bool
    public var bookmarkedOnly: Bool
    public var downloadedOnly: Bool

    public init(
        showRead: Bool = true,
        showUnread: Bool = true,
        bookmarkedOnly: Bool = false,
        downloadedOnly: Bool = false
    ) {
        self.showRead = showRead
        self.showUnread = showUnread
        self.bookmarkedOnly = bookmarkedOnly
        self.downloadedOnly = downloadedOnly
    }
}
