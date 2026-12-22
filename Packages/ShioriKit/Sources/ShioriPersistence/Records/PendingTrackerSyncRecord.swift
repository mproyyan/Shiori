import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `pending_tracker_sync` table.
struct PendingTrackerSyncRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "pending_tracker_sync"

    var id: Int64?
    var bindingID: Int64
    var payloadJSON: String
    var retryCount: Int
    var nextAttemptAt: Double
    var createdAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case bindingID = "binding_id"
        case payloadJSON = "payload_json"
        case retryCount = "retry_count"
        case nextAttemptAt = "next_attempt_at"
        case createdAt = "created_at"
    }

    init(domain: PendingTrackerSync) {
        self.id = domain.id
        self.bindingID = domain.bindingID
        self.payloadJSON = domain.payloadJSON
        self.retryCount = domain.retryCount
        self.nextAttemptAt = domain.nextAttemptAt.timeIntervalSince1970
        self.createdAt = domain.createdAt.timeIntervalSince1970
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> PendingTrackerSync {
        PendingTrackerSync(
            id: id,
            bindingID: bindingID,
            payloadJSON: payloadJSON,
            retryCount: retryCount,
            nextAttemptAt: Date(timeIntervalSince1970: nextAttemptAt),
            createdAt: Date(timeIntervalSince1970: createdAt)
        )
    }
}
