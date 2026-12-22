import Foundation

/// Supported external manga tracking services.
public enum TrackerServiceID: String, CaseIterable, Identifiable, Sendable, Hashable, Codable {
    case anilist
    case myanimelist
    case kitsu
    case mangaupdates

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .anilist: "AniList"
        case .myanimelist: "MyAnimeList"
        case .kitsu: "Kitsu"
        case .mangaupdates: "MangaUpdates"
        }
    }

    /// Whether the tracker authenticates via username/password credential login instead of browser OAuth.
    public var usesCredentialLogin: Bool {
        switch self {
        case .kitsu, .mangaupdates: true
        case .anilist, .myanimelist: false
        }
    }

    /// Mihon `.tachibk` `BackupTracking.syncId` mapping (`1` = MAL, `2` = AniList, `3` = Kitsu, `7` = MangaUpdates).
    public var mihonSyncID: Int {
        switch self {
        case .myanimelist: 1
        case .anilist: 2
        case .kitsu: 3
        case .mangaupdates: 7
        }
    }

    public static func from(mihonSyncID: Int) -> TrackerServiceID? {
        switch mihonSyncID {
        case 1: .myanimelist
        case 2: .anilist
        case 3: .kitsu
        case 7: .mangaupdates
        default: nil
        }
    }
}
