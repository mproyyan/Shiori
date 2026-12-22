import Foundation
import GRDB
import ShioriCore

/// GRDB record mapping the `download_queue` table.
struct DownloadQueueRecord: Codable, FetchableRecord, MutablePersistableRecord, Sendable {
    static let databaseTableName = "download_queue"

    var id: Int64?
    var chapterID: Int64
    var mangaID: Int64
    var sourceID: String
    var state: Int
    var priority: Int
    var downloadedPages: Int
    var totalPages: Int
    var bytesDownloaded: Int64
    var retryCount: Int
    var lastErrorCode: String?
    var lastErrorMessage: String?
    var enqueuedAt: Double
    var updatedAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case chapterID = "chapter_id"
        case mangaID = "manga_id"
        case sourceID = "source_id"
        case state
        case priority
        case downloadedPages = "downloaded_pages"
        case totalPages = "total_pages"
        case bytesDownloaded = "bytes_downloaded"
        case retryCount = "retry_count"
        case lastErrorCode = "last_error_code"
        case lastErrorMessage = "last_error_message"
        case enqueuedAt = "enqueued_at"
        case updatedAt = "updated_at"
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain(
        mangaTitle: String? = nil,
        chapterName: String? = nil,
        chapterNumber: Double? = nil
    ) -> DownloadQueueItem {
        DownloadQueueItem(
            id: id,
            chapterID: chapterID,
            mangaID: mangaID,
            sourceID: sourceID,
            state: DownloadState(rawValue: state) ?? .queued,
            priority: priority,
            downloadedPages: downloadedPages,
            totalPages: totalPages,
            bytesDownloaded: bytesDownloaded,
            retryCount: retryCount,
            lastErrorCode: lastErrorCode,
            lastErrorMessage: lastErrorMessage,
            enqueuedAt: Date(timeIntervalSince1970: enqueuedAt),
            updatedAt: Date(timeIntervalSince1970: updatedAt),
            mangaTitle: mangaTitle,
            chapterName: chapterName,
            chapterNumber: chapterNumber
        )
    }
}
