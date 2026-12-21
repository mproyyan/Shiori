import Foundation

/// Controls whether automatic library updates refresh a manga.
public enum UpdateStrategy: Int, Sendable, Codable, Hashable, CaseIterable {
    case alwaysUpdate = 0
    case onlyFetchOnce = 1
}
