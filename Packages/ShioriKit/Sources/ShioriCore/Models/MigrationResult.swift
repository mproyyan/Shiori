import Foundation

/// Summary returned after migrating or copying a manga onto a target source.
public struct MigrationResult: Sendable, Equatable, Codable {
    public let sourceMangaID: Int64
    public let targetMangaID: Int64
    public let targetSourceID: String
    public let targetTitle: String
    public let mode: MigrationMode
    public let matchedChaptersCount: Int
    public let transferredCategoriesCount: Int
    public let transferredTrackersCount: Int
    public var deletedOldDownloads: Bool

    public init(
        sourceMangaID: Int64,
        targetMangaID: Int64,
        targetSourceID: String,
        targetTitle: String,
        mode: MigrationMode,
        matchedChaptersCount: Int,
        transferredCategoriesCount: Int,
        transferredTrackersCount: Int,
        deletedOldDownloads: Bool = false
    ) {
        self.sourceMangaID = sourceMangaID
        self.targetMangaID = targetMangaID
        self.targetSourceID = targetSourceID
        self.targetTitle = targetTitle
        self.mode = mode
        self.matchedChaptersCount = matchedChaptersCount
        self.transferredCategoriesCount = transferredCategoriesCount
        self.transferredTrackersCount = transferredTrackersCount
        self.deletedOldDownloads = deletedOldDownloads
    }
}
