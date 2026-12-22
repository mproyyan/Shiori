import Foundation

/// Per-page metadata recorded inside a committed chapter's `manifest.json`.
public struct DownloadedPageManifestEntry: Sendable, Codable, Equatable, Hashable {
    public let index: Int
    public let filename: String
    public let byteSize: Int64
    public let sha256: String

    public init(index: Int, filename: String, byteSize: Int64, sha256: String) {
        self.index = index
        self.filename = filename
        self.byteSize = byteSize
        self.sha256 = sha256
    }
}

/// Integrity manifest written atomically into a chapter directory before promoting it from staging.
public struct DownloadedChapterManifest: Sendable, Codable, Equatable, Hashable {
    public let schemaVersion: Int
    public let sourceID: String
    public let mangaID: Int64
    public let chapterID: Int64
    public let completedAt: Date
    public let pages: [DownloadedPageManifestEntry]

    public var totalBytes: Int64 {
        pages.reduce(0) { $0 + $1.byteSize }
    }

    public init(
        schemaVersion: Int = 1,
        sourceID: String,
        mangaID: Int64,
        chapterID: Int64,
        completedAt: Date = .now,
        pages: [DownloadedPageManifestEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.sourceID = sourceID
        self.mangaID = mangaID
        self.chapterID = chapterID
        self.completedAt = completedAt
        self.pages = pages
    }
}
