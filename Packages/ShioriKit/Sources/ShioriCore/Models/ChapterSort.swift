import Foundation

/// Sort order for displaying chapters on Manga Detail.
public enum ChapterSort: String, Sendable, Codable, Hashable, CaseIterable {
    case sourceOrderAscending
    case sourceOrderDescending
    case chapterNumberAscending
    case chapterNumberDescending
    case uploadDateAscending
    case uploadDateDescending
}
