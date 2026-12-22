import Foundation

/// Link between a local `Manga` row and a remote AniList or MyAnimeList entry.
public struct TrackerBinding: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int64?
    public let mangaID: Int64
    public let serviceID: TrackerServiceID
    public var remoteMediaID: String
    public var remoteTitle: String
    public var remoteURL: String?
    public var status: TrackerStatus
    public var lastChapterRead: Double
    public var totalChapters: Int?
    public var score: Double
    public var startedAt: Date?
    public var finishedAt: Date?
    public var lastSyncedAt: Date?
    public var syncState: TrackerSyncState
    public var lastError: String?

    public init(
        id: Int64? = nil,
        mangaID: Int64,
        serviceID: TrackerServiceID,
        remoteMediaID: String,
        remoteTitle: String,
        remoteURL: String? = nil,
        status: TrackerStatus = .reading,
        lastChapterRead: Double = 0,
        totalChapters: Int? = nil,
        score: Double = 0,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        lastSyncedAt: Date? = nil,
        syncState: TrackerSyncState = .synced,
        lastError: String? = nil
    ) {
        self.id = id
        self.mangaID = mangaID
        self.serviceID = serviceID
        self.remoteMediaID = remoteMediaID
        self.remoteTitle = remoteTitle
        self.remoteURL = remoteURL
        self.status = status
        self.lastChapterRead = lastChapterRead
        self.totalChapters = totalChapters
        self.score = score
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.lastSyncedAt = lastSyncedAt
        self.syncState = syncState
        self.lastError = lastError
    }
}
