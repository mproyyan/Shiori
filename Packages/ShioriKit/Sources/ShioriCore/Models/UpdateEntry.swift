import Foundation

/// Projected newly fetched chapter entry displayed in the Updates tab.
public struct UpdateEntry: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int64 { chapterID }
    public let mangaID: Int64
    public let mangaTitle: String
    public let mangaThumbnailURL: String?
    public let sourceID: String
    public let chapterID: Int64
    public let chapterName: String
    public let chapterNumber: Double
    public let dateFetched: Date
    public let dateUploaded: Date?
    public let isRead: Bool
    public let isDownloaded: Bool

    public init(
        mangaID: Int64,
        mangaTitle: String,
        mangaThumbnailURL: String?,
        sourceID: String,
        chapterID: Int64,
        chapterName: String,
        chapterNumber: Double,
        dateFetched: Date,
        dateUploaded: Date?,
        isRead: Bool,
        isDownloaded: Bool
    ) {
        self.mangaID = mangaID
        self.mangaTitle = mangaTitle
        self.mangaThumbnailURL = mangaThumbnailURL
        self.sourceID = sourceID
        self.chapterID = chapterID
        self.chapterName = chapterName
        self.chapterNumber = chapterNumber
        self.dateFetched = dateFetched
        self.dateUploaded = dateUploaded
        self.isRead = isRead
        self.isDownloaded = isDownloaded
    }
}
