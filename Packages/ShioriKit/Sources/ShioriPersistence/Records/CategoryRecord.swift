import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `category` table.
struct CategoryRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "category"

    var id: Int64?
    var name: String
    var sortOrder: Int
    var flags: Int

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case sortOrder = "sort_order"
        case flags
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    init(domain: ShioriCore.Category) {
        self.id = domain.id
        self.name = domain.name
        self.sortOrder = domain.sortOrder
        self.flags = domain.flags
    }

    func toDomain() -> ShioriCore.Category {
        ShioriCore.Category(id: id, name: name, sortOrder: sortOrder, flags: flags)
    }
}
