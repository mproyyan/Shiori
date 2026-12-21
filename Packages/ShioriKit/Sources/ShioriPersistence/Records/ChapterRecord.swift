import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `chapter` table.
struct ChapterRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "chapter"

    var id: Int64?
    var mangaID: Int64
    var url: String
    var name: String
    var chapterNumber: Double
    var scanlator: String?
    var dateUploaded: Double?
    var dateFetched: Double
    var sourceOrder: Int
    var isRead: Bool
    var isBookmarked: Bool
    var lastPageRead: Int
    var totalPages: Int?
    var isDownloaded: Bool
    var downloadBytes: Int64

    enum CodingKeys: String, CodingKey {
        case id
        case mangaID = "manga_id"
        case url
        case name
        case chapterNumber = "chapter_number"
        case scanlator
        case dateUploaded = "date_uploaded"
        case dateFetched = "date_fetched"
        case sourceOrder = "source_order"
        case isRead = "is_read"
        case isBookmarked = "is_bookmarked"
        case lastPageRead = "last_page_read"
        case totalPages = "total_pages"
        case isDownloaded = "is_downloaded"
        case downloadBytes = "download_bytes"
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    init(domain: Chapter) {
        self.id = domain.id
        self.mangaID = domain.mangaID
        self.url = domain.url
        self.name = domain.name
        self.chapterNumber = domain.chapterNumber
        self.scanlator = domain.scanlator
        self.dateUploaded = domain.dateUploaded?.timeIntervalSince1970
        self.dateFetched = domain.dateFetched.timeIntervalSince1970
        self.sourceOrder = domain.sourceOrder
        self.isRead = domain.isRead
        self.isBookmarked = domain.isBookmarked
        self.lastPageRead = domain.lastPageRead
        self.totalPages = domain.totalPages
        self.isDownloaded = domain.isDownloaded
        self.downloadBytes = domain.downloadBytes
    }

    func toDomain() -> Chapter {
        Chapter(
            id: id,
            mangaID: mangaID,
            url: url,
            name: name,
            chapterNumber: chapterNumber,
            scanlator: scanlator,
            dateUploaded: dateUploaded.map(Date.init(timeIntervalSince1970:)),
            dateFetched: Date(timeIntervalSince1970: dateFetched),
            sourceOrder: sourceOrder,
            isRead: isRead,
            isBookmarked: isBookmarked,
            lastPageRead: lastPageRead,
            totalPages: totalPages,
            isDownloaded: isDownloaded,
            downloadBytes: downloadBytes
        )
    }
}
