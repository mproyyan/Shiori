import Foundation

/// Sorting options for the user's manga library.
public enum LibrarySortOption: String, Sendable, Codable, Hashable, CaseIterable {
    case alphabetical
    case lastRead
    case dateAdded
    case unreadCount
    case totalChapters
}
