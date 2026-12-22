import Foundation

/// Normalized reading list status shared across external manga trackers.
public enum TrackerStatus: Int, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case reading = 1
    case planToRead = 2
    case completed = 3
    case onHold = 4
    case dropped = 5
    case rereading = 6

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .reading: "Reading"
        case .planToRead: "Plan to Read"
        case .completed: "Completed"
        case .onHold: "On Hold"
        case .dropped: "Dropped"
        case .rereading: "Rereading"
        }
    }
}
