import Foundation

/// A queued, active, paused, failed, or completed chapter download entry.
public struct DownloadQueueItem: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64?
    public let chapterID: Int64
    public let mangaID: Int64
    public let sourceID: String
    public var state: DownloadState
    public var priority: Int
    public var downloadedPages: Int
    public var totalPages: Int
    public var bytesDownloaded: Int64
    public var retryCount: Int
    public var lastErrorCode: String?
    public var lastErrorMessage: String?
    public var enqueuedAt: Date
    public var updatedAt: Date
    public var mangaTitle: String?
    public var chapterName: String?
    public var chapterNumber: Double?

    public var progress: Double {
        guard totalPages > 0 else { return 0.0 }
        return min(1.0, max(0.0, Double(downloadedPages) / Double(totalPages)))
    }

    public init(
        id: Int64? = nil,
        chapterID: Int64,
        mangaID: Int64,
        sourceID: String,
        state: DownloadState = .queued,
        priority: Int = 0,
        downloadedPages: Int = 0,
        totalPages: Int = 0,
        bytesDownloaded: Int64 = 0,
        retryCount: Int = 0,
        lastErrorCode: String? = nil,
        lastErrorMessage: String? = nil,
        enqueuedAt: Date = .now,
        updatedAt: Date = .now,
        mangaTitle: String? = nil,
        chapterName: String? = nil,
        chapterNumber: Double? = nil
    ) {
        self.id = id
        self.chapterID = chapterID
        self.mangaID = mangaID
        self.sourceID = sourceID
        self.state = state
        self.priority = priority
        self.downloadedPages = downloadedPages
        self.totalPages = totalPages
        self.bytesDownloaded = bytesDownloaded
        self.retryCount = retryCount
        self.lastErrorCode = lastErrorCode
        self.lastErrorMessage = lastErrorMessage
        self.enqueuedAt = enqueuedAt
        self.updatedAt = updatedAt
        self.mangaTitle = mangaTitle
        self.chapterName = chapterName
        self.chapterNumber = chapterNumber
    }
}
