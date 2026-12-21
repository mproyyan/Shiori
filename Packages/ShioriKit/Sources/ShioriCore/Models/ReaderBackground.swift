import Foundation

/// Background theme rendered behind manga pages in the reader.
public enum ReaderBackground: Int, Sendable, Codable, Hashable, CaseIterable {
    case black = 0
    case darkGray = 1
    case gray = 2
    case white = 3
    case automatic = 4
}
