import Foundation
import GRDB

/// GRDB join record mapped to the `manga_category` table.
struct MangaCategoryRecord: Codable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "manga_category"

    var mangaID: Int64
    var categoryID: Int64

    enum CodingKeys: String, CodingKey {
        case mangaID = "manga_id"
        case categoryID = "category_id"
    }
}
