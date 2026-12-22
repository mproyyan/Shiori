import Foundation

/// Live progress snapshot emitted by `LibraryUpdater` during a foreground refresh run.
public struct LibraryUpdateProgress: Sendable, Equatable {
    public let completed: Int
    public let total: Int
    public let currentTitle: String

    public init(completed: Int, total: Int, currentTitle: String) {
        self.completed = completed
        self.total = total
        self.currentTitle = currentTitle
    }
}

/// Final summary returned when a Smart Library Update run finishes or cancels.
public struct LibraryUpdateSummary: Sendable, Equatable {
    public let updatedMangaCount: Int
    public let newChaptersCount: Int
    public let failedCount: Int
    public let wasCancelled: Bool

    public init(
        updatedMangaCount: Int,
        newChaptersCount: Int,
        failedCount: Int,
        wasCancelled: Bool
    ) {
        self.updatedMangaCount = updatedMangaCount
        self.newChaptersCount = newChaptersCount
        self.failedCount = failedCount
        self.wasCancelled = wasCancelled
    }
}
