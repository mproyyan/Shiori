import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `tracker_account` table.
struct TrackerAccountRecord: Codable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "tracker_account"

    var serviceID: String
    var username: String
    var avatarURL: String?
    var userRemoteID: String?
    var connectedAt: Double
    var lastSyncAt: Double?

    enum CodingKeys: String, CodingKey {
        case serviceID = "service_id"
        case username
        case avatarURL = "avatar_url"
        case userRemoteID = "user_remote_id"
        case connectedAt = "connected_at"
        case lastSyncAt = "last_sync_at"
    }

    init(domain: TrackerAccount) {
        self.serviceID = domain.serviceID.rawValue
        self.username = domain.username
        self.avatarURL = domain.avatarURL
        self.userRemoteID = domain.userRemoteID
        self.connectedAt = domain.connectedAt.timeIntervalSince1970
        self.lastSyncAt = domain.lastSyncAt?.timeIntervalSince1970
    }

    func toDomain() -> TrackerAccount? {
        guard let service = TrackerServiceID(rawValue: serviceID) else { return nil }
        return TrackerAccount(
            serviceID: service,
            username: username,
            avatarURL: avatarURL,
            userRemoteID: userRemoteID,
            connectedAt: Date(timeIntervalSince1970: connectedAt),
            lastSyncAt: lastSyncAt.map { Date(timeIntervalSince1970: $0) }
        )
    }
}
