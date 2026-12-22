import Foundation

/// Supported external manga tracking services.
public enum TrackerServiceID: String, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case anilist
    case myanimelist

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .anilist: "AniList"
        case .myanimelist: "MyAnimeList"
        }
    }

    /// Mihon `.tachibk` `BackupTracking.syncId` mapping (`1` = MAL, `2` = AniList).
    public var mihonSyncID: Int {
        switch self {
        case .myanimelist: 1
        case .anilist: 2
        }
    }

    public static func from(mihonSyncID: Int) -> TrackerServiceID? {
        switch mihonSyncID {
        case 1: .myanimelist
        case 2: .anilist
        default: nil
        }
    }
}
