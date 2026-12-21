import Foundation

/// Reading layout and direction mode for the native reader.
public enum ReadingMode: Int, Sendable, Codable, Hashable, CaseIterable {
    case rightToLeft = 0
    case leftToRight = 1
    case vertical = 2
    case webtoon = 3
    case continuousVertical = 4
}
