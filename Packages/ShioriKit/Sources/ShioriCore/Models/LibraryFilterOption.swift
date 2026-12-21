import Foundation

/// Filter toggles for narrowing the library shelf.
public enum LibraryFilterOption: String, Sendable, Codable, Hashable, CaseIterable {
    case unread
    case started
    case completed
    case hasBookmarks
    case downloadedOnly
}
