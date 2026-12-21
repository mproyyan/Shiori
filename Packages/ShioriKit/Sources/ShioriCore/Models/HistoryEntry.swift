import Foundation

/// Joined presentation model representing an entry in the History tab.
public struct HistoryEntry: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64
    public let mangaID: Int64
    public let mangaTitle: String
    public let thumbnailURL: String?
    public let chapterID: Int64
    public let chapterName: String
    public let chapterNumber: Double
    public let lastReadAt: Date

    public init(
        id: Int64,
        mangaID: Int64,
        mangaTitle: String,
        thumbnailURL: String? = nil,
        chapterID: Int64,
        chapterName: String,
        chapterNumber: Double = -1.0,
        lastReadAt: Date
    ) {
        self.id = id
        self.mangaID = mangaID
        self.mangaTitle = mangaTitle
        self.thumbnailURL = thumbnailURL
        self.chapterID = chapterID
        self.chapterName = chapterName
        self.chapterNumber = chapterNumber
        self.lastReadAt = lastReadAt
    }
}
