import Foundation
import ShioriCore

/// Describes a chapter boundary transition card shown at the start or end of a chapter.
public struct ChapterTransitionInfo: Sendable, Equatable {
    public enum Direction: String, Sendable, Equatable {
        case next
        case previous
    }

    public let direction: Direction
    public let currentChapter: Chapter
    public let targetChapter: Chapter?
    public let missingChapterWarning: String?

    public init(
        direction: Direction,
        currentChapter: Chapter,
        targetChapter: Chapter?,
        missingChapterWarning: String? = nil
    ) {
        self.direction = direction
        self.currentChapter = currentChapter
        self.targetChapter = targetChapter
        self.missingChapterWarning = missingChapterWarning
    }
}
