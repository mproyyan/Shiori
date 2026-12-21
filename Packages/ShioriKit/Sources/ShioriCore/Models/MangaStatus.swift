import Foundation

/// Reading status for a manga series.
public enum MangaStatus: Int, Sendable, Codable, Hashable, CaseIterable {
    case unknown = 0
    case ongoing = 1
    case completed = 2
    case licensed = 3
    case publishingFinished = 4
    case cancelled = 5
    case onHiatus = 6
}
