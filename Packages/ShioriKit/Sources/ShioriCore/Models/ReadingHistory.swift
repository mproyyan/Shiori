import Foundation

/// Reading session history record linked to a manga and chapter.
public struct ReadingHistory: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64?
    public let mangaID: Int64
    public let chapterID: Int64
    public var lastReadAt: Date
    public var sessionDurationSeconds: Int

    public init(
        id: Int64? = nil,
        mangaID: Int64,
        chapterID: Int64,
        lastReadAt: Date = .now,
        sessionDurationSeconds: Int = 0
    ) {
        self.id = id
        self.mangaID = mangaID
        self.chapterID = chapterID
        self.lastReadAt = lastReadAt
        self.sessionDurationSeconds = sessionDurationSeconds
    }
}
