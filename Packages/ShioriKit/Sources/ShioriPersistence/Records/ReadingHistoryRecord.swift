import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `reading_history` table.
struct ReadingHistoryRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "reading_history"

    var id: Int64?
    var mangaID: Int64
    var chapterID: Int64
    var lastReadAt: Double
    var sessionDurationSeconds: Int

    enum CodingKeys: String, CodingKey {
        case id
        case mangaID = "manga_id"
        case chapterID = "chapter_id"
        case lastReadAt = "last_read_at"
        case sessionDurationSeconds = "session_duration_seconds"
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> ReadingHistory {
        ReadingHistory(
            id: id,
            mangaID: mangaID,
            chapterID: chapterID,
            lastReadAt: Date(timeIntervalSince1970: lastReadAt),
            sessionDurationSeconds: sessionDurationSeconds
        )
    }
}
