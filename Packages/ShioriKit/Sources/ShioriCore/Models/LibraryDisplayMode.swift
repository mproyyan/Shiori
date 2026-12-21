import Foundation

/// Display density mode for the library shelf.
public enum LibraryDisplayMode: String, Sendable, Codable, Hashable, CaseIterable {
    case compactGrid
    case comfortableGrid
    case list
}
