import Foundation

/// Aggregated offline storage usage for a single manga across its downloaded chapters.
public struct MangaStorageSummary: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: Int64
    public let sourceID: String
    public let title: String
    public let thumbnailURL: String?
    public let downloadedChapterCount: Int
    public let readDownloadedChapterCount: Int
    public let totalBytes: Int64

    public init(
        id: Int64,
        sourceID: String,
        title: String,
        thumbnailURL: String? = nil,
        downloadedChapterCount: Int,
        readDownloadedChapterCount: Int,
        totalBytes: Int64
    ) {
        self.id = id
        self.sourceID = sourceID
        self.title = title
        self.thumbnailURL = thumbnailURL
        self.downloadedChapterCount = downloadedChapterCount
        self.readDownloadedChapterCount = readDownloadedChapterCount
        self.totalBytes = totalBytes
    }
}
