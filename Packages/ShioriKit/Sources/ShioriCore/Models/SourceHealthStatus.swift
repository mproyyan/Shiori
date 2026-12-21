import Foundation

/// Rolling passive health status tracked per online manga source.
public enum SourceHealthStatus: String, Sendable, Equatable, Hashable, Codable {
    case unknown
    case healthy
    case degraded
    case challengeRequired
    case unreachable
}
