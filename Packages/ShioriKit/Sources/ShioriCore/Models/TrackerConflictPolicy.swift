import Foundation

/// Policy controlling how local vs. remote tracker progress conflicts are resolved.
public enum TrackerConflictPolicy: String, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case keepHigher
    case alwaysAsk
    case localWins

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .keepHigher: "Keep Higher Progress"
        case .alwaysAsk: "Always Ask"
        case .localWins: "Local Wins"
        }
    }
}
