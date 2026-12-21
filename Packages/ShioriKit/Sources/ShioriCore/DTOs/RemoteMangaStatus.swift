import Foundation

/// String-backed manga status returned by JS Extension API v1.0.
public enum RemoteMangaStatus: String, Sendable, Codable, Hashable, CaseIterable {
    case unknown
    case ongoing
    case completed
    case licensed
    case publishingFinished
    case cancelled
    case onHiatus

    public var domainStatus: MangaStatus {
        switch self {
        case .unknown: .unknown
        case .ongoing: .ongoing
        case .completed: .completed
        case .licensed: .licensed
        case .publishingFinished: .publishingFinished
        case .cancelled: .cancelled
        case .onHiatus: .onHiatus
        }
    }
}
