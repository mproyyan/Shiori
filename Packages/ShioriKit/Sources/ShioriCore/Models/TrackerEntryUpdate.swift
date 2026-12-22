import Foundation

/// Mutation payload pushed to an external tracker.
public struct TrackerEntryUpdate: Sendable, Equatable, Hashable, Codable {
    public let remoteMediaID: String
    public let status: TrackerStatus
    public let lastChapterRead: Double
    public let score: Double
    public let startedAt: Date?
    public let finishedAt: Date?

    public init(
        remoteMediaID: String,
        status: TrackerStatus,
        lastChapterRead: Double,
        score: Double = 0,
        startedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.remoteMediaID = remoteMediaID
        self.status = status
        self.lastChapterRead = lastChapterRead
        self.score = score
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }
}
