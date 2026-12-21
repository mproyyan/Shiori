import Foundation
import ShioriCore

/// Resolves canonical reading order and adjacent chapter transitions (including gap warnings).
public enum ChapterNavigator {
    public static func orderedChapters(_ chapters: [Chapter]) -> [Chapter] {
        chapters.sorted { lhs, rhs in
            if lhs.chapterNumber >= 0 && rhs.chapterNumber >= 0 && lhs.chapterNumber != rhs.chapterNumber {
                return lhs.chapterNumber < rhs.chapterNumber
            }
            return lhs.sourceOrder < rhs.sourceOrder
        }
    }

    public static func nextTransition(from currentChapter: Chapter, in chapters: [Chapter]) -> ChapterTransitionInfo {
        let ordered = orderedChapters(chapters)
        guard let index = ordered.firstIndex(where: { $0.id == currentChapter.id }),
              index + 1 < ordered.count else {
            return ChapterTransitionInfo(direction: .next, currentChapter: currentChapter, targetChapter: nil)
        }
        let target = ordered[index + 1]
        return ChapterTransitionInfo(
            direction: .next,
            currentChapter: currentChapter,
            targetChapter: target,
            missingChapterWarning: gapWarning(from: currentChapter, to: target)
        )
    }

    public static func previousTransition(from currentChapter: Chapter, in chapters: [Chapter]) -> ChapterTransitionInfo {
        let ordered = orderedChapters(chapters)
        guard let index = ordered.firstIndex(where: { $0.id == currentChapter.id }),
              index - 1 >= 0 else {
            return ChapterTransitionInfo(direction: .previous, currentChapter: currentChapter, targetChapter: nil)
        }
        let target = ordered[index - 1]
        return ChapterTransitionInfo(
            direction: .previous,
            currentChapter: currentChapter,
            targetChapter: target,
            missingChapterWarning: gapWarning(from: target, to: currentChapter)
        )
    }

    private static func gapWarning(from lower: Chapter, to upper: Chapter) -> String? {
        guard lower.chapterNumber >= 0, upper.chapterNumber >= 0 else { return nil }
        let delta = upper.chapterNumber - lower.chapterNumber
        guard delta > 1.0001 else { return nil }
        let fromText = formatNumber(lower.chapterNumber)
        let toText = formatNumber(upper.chapterNumber)
        return "Jump: Ch. \(fromText) → Ch. \(toText)"
    }

    private static func formatNumber(_ value: Double) -> String {
        let style = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "en_US_POSIX"))
        if value.rounded() == value {
            return value.formatted(style.precision(.fractionLength(0)).grouping(.never))
        }
        return value.formatted(style.precision(.fractionLength(1)).grouping(.never))
    }
}
