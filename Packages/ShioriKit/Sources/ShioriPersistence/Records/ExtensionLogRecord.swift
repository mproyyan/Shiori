import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `extension_log` table.
struct ExtensionLogRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "extension_log"

    var id: Int64?
    var extensionID: String
    var level: String
    var message: String
    var stackTrace: String?
    var createdAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case extensionID = "extension_id"
        case level
        case message
        case stackTrace = "stack_trace"
        case createdAt = "created_at"
    }

    init(domain: PersistedExtensionLog) {
        self.id = domain.id
        self.extensionID = domain.extensionID
        self.level = domain.level
        self.message = domain.message
        self.stackTrace = domain.stackTrace
        self.createdAt = domain.createdAt.timeIntervalSince1970
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> PersistedExtensionLog {
        PersistedExtensionLog(
            id: id,
            extensionID: extensionID,
            level: level,
            message: message,
            stackTrace: stackTrace,
            createdAt: Date(timeIntervalSince1970: createdAt)
        )
    }
}
