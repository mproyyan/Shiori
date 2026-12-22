import Foundation

/// Remote reading list state returned by an external tracker.
public struct TrackerRemoteEntry: Sendable, Equatable, Hashable, Codable {
    public let serviceID: TrackerServiceID
    public let remoteMediaID: String
    public let status: TrackerStatus
    public let lastChapterRead: Double
    public let totalChapters: Int?
    public let score: Double
    public let startedAt: Date?
    public let finishedAt: Date?

    public init(
        serviceID: TrackerServiceID,
        remoteMediaID: String,
        status: TrackerStatus,
        lastChapterRead: Double,
        totalChapters: Int? = nil,
        score: Double = 0,
        startedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.serviceID = serviceID
        self.remoteMediaID = remoteMediaID
        self.status = status
        self.lastChapterRead = lastChapterRead
        self.totalChapters = totalChapters
        self.score = score
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }
}
