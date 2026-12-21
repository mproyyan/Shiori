import Foundation

/// Summary returned after merging remote chapters into local persistence.
public struct ChapterMergeResult: Sendable, Equatable, Hashable, Codable {
    public let insertedCount: Int
    public let updatedCount: Int
    public let retainedMissingCount: Int

    public init(
        insertedCount: Int,
        updatedCount: Int,
        retainedMissingCount: Int = 0
    ) {
        self.insertedCount = insertedCount
        self.updatedCount = updatedCount
        self.retainedMissingCount = retainedMissingCount
    }
}
