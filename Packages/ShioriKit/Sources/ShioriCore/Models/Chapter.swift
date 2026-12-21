import Foundation

/// Core domain representation of a chapter belonging to a manga.
public struct Chapter: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64?
    public let mangaID: Int64
    public let url: String
    public var name: String
    /// Chapter number, using `-1.0` when unparsed/unknown (Mihon convention).
    public var chapterNumber: Double
    public var scanlator: String?
    public var dateUploaded: Date?
    public var dateFetched: Date
    public var sourceOrder: Int
    public var isRead: Bool
    public var isBookmarked: Bool
    public var lastPageRead: Int
    public var totalPages: Int?
    public var isDownloaded: Bool
    public var downloadBytes: Int64

    public init(
        id: Int64? = nil,
        mangaID: Int64,
        url: String,
        name: String,
        chapterNumber: Double = -1.0,
        scanlator: String? = nil,
        dateUploaded: Date? = nil,
        dateFetched: Date = .now,
        sourceOrder: Int = 0,
        isRead: Bool = false,
        isBookmarked: Bool = false,
        lastPageRead: Int = 0,
        totalPages: Int? = nil,
        isDownloaded: Bool = false,
        downloadBytes: Int64 = 0
    ) {
        self.id = id
        self.mangaID = mangaID
        self.url = url
        self.name = name
        self.chapterNumber = chapterNumber
        self.scanlator = scanlator
        self.dateUploaded = dateUploaded
        self.dateFetched = dateFetched
        self.sourceOrder = sourceOrder
        self.isRead = isRead
        self.isBookmarked = isBookmarked
        self.lastPageRead = lastPageRead
        self.totalPages = totalPages
        self.isDownloaded = isDownloaded
        self.downloadBytes = downloadBytes
    }
}
