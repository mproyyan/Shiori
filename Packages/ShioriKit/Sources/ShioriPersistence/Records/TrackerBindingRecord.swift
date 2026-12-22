import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `tracker_binding` table.
struct TrackerBindingRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "tracker_binding"

    var id: Int64?
    var mangaID: Int64
    var serviceID: String
    var remoteMediaID: String
    var remoteTitle: String
    var remoteURL: String?
    var status: Int
    var lastChapterRead: Double
    var totalChapters: Int?
    var score: Double
    var startedAt: Double?
    var finishedAt: Double?
    var lastSyncedAt: Double?
    var syncState: Int
    var lastError: String?

    enum CodingKeys: String, CodingKey {
        case id
        case mangaID = "manga_id"
        case serviceID = "service_id"
        case remoteMediaID = "remote_media_id"
        case remoteTitle = "remote_title"
        case remoteURL = "remote_url"
        case status
        case lastChapterRead = "last_chapter_read"
        case totalChapters = "total_chapters"
        case score
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case lastSyncedAt = "last_synced_at"
        case syncState = "sync_state"
        case lastError = "last_error"
    }

    init(domain: TrackerBinding) {
        self.id = domain.id
        self.mangaID = domain.mangaID
        self.serviceID = domain.serviceID.rawValue
        self.remoteMediaID = domain.remoteMediaID
        self.remoteTitle = domain.remoteTitle
        self.remoteURL = domain.remoteURL
        self.status = domain.status.rawValue
        self.lastChapterRead = domain.lastChapterRead
        self.totalChapters = domain.totalChapters
        self.score = domain.score
        self.startedAt = domain.startedAt?.timeIntervalSince1970
        self.finishedAt = domain.finishedAt?.timeIntervalSince1970
        self.lastSyncedAt = domain.lastSyncedAt?.timeIntervalSince1970
        self.syncState = domain.syncState.rawValue
        self.lastError = domain.lastError
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> TrackerBinding? {
        guard let service = TrackerServiceID(rawValue: serviceID) else { return nil }
        return TrackerBinding(
            id: id,
            mangaID: mangaID,
            serviceID: service,
            remoteMediaID: remoteMediaID,
            remoteTitle: remoteTitle,
            remoteURL: remoteURL,
            status: TrackerStatus(rawValue: status) ?? .reading,
            lastChapterRead: lastChapterRead,
            totalChapters: totalChapters,
            score: score,
            startedAt: startedAt.map { Date(timeIntervalSince1970: $0) },
            finishedAt: finishedAt.map { Date(timeIntervalSince1970: $0) },
            lastSyncedAt: lastSyncedAt.map { Date(timeIntervalSince1970: $0) },
            syncState: TrackerSyncState(rawValue: syncState) ?? .synced,
            lastError: lastError
        )
    }
}
