import Foundation
import GRDB

/// GRDB persistence record mapped to the `duplicate_ignore` table.
struct DuplicateIgnoreRecord: Codable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "duplicate_ignore"

    var mangaIDA: Int64
    var mangaIDB: Int64
    var createdAt: Double

    enum CodingKeys: String, CodingKey {
        case mangaIDA = "manga_id_a"
        case mangaIDB = "manga_id_b"
        case createdAt = "created_at"
    }

    init(mangaIDA: Int64, mangaIDB: Int64, createdAt: Date = Date()) {
        self.mangaIDA = min(mangaIDA, mangaIDB)
        self.mangaIDB = max(mangaIDA, mangaIDB)
        self.createdAt = createdAt.timeIntervalSince1970
    }
}
