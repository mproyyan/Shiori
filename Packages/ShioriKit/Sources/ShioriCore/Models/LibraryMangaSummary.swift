import Foundation

/// Lightweight projection model used for rendering Library grid/list cells.
public struct LibraryMangaSummary: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64
    public let title: String
    public let thumbnailURL: String?
    public let sourceID: String
    public let status: MangaStatus
    public let dateAdded: Date?
    public let totalChapters: Int
    public let unreadCount: Int
    public let downloadedCount: Int
    public let lastReadAt: Date?

    public init(
        id: Int64,
        title: String,
        thumbnailURL: String? = nil,
        sourceID: String,
        status: MangaStatus = .unknown,
        dateAdded: Date? = nil,
        totalChapters: Int = 0,
        unreadCount: Int = 0,
        downloadedCount: Int = 0,
        lastReadAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.sourceID = sourceID
        self.status = status
        self.dateAdded = dateAdded
        self.totalChapters = totalChapters
        self.unreadCount = unreadCount
        self.downloadedCount = downloadedCount
        self.lastReadAt = lastReadAt
    }
}
