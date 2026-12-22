import Foundation

/// Synchronization state for a local `TrackerBinding`.
public enum TrackerSyncState: Int, Sendable, Hashable, Codable {
    case synced = 0
    case pendingPush = 1
    case error = 2
}
