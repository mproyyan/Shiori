import Foundation

/// Errors raised during backup encoding, validation, preview, or restore.
public enum BackupError: Error, Sendable, Equatable, LocalizedError {
    case invalidFormat(String)
    case corruptArchive(String)
    case unsupportedSchemaVersion(Int)
    case restoreFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let detail):
            "Invalid backup format: \(detail)"
        case .corruptArchive(let detail):
            "Corrupt backup archive: \(detail)"
        case .unsupportedSchemaVersion(let version):
            "Unsupported backup schema version: \(version)."
        case .restoreFailed(let detail):
            "Backup restore failed: \(detail)"
        }
    }
}

/// Supported backup archive formats.
public enum BackupFormat: String, Sendable, Equatable, Codable {
    case shioribk
    case tachibk
    case portableJSON
}

/// Conflict behavior when restoring a backup archive.
public enum BackupRestoreMode: String, CaseIterable, Identifiable, Sendable, Equatable {
    case merge
    case replace

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .merge: "Merge (Keep Existing)"
        case .replace: "Replace Library"
        }
    }
}

/// Section toggles applied when exporting a `.shioribk` archive.
public struct BackupSectionOptions: Sendable, Equatable {
    public var includeManga: Bool
    public var includeChapters: Bool
    public var includeCategories: Bool
    public var includeHistory: Bool
    public var includeTracking: Bool
    public var includeExtensionRepos: Bool
    public var includeSettings: Bool

    public static let all = BackupSectionOptions()

    public init(
        includeManga: Bool = true,
        includeChapters: Bool = true,
        includeCategories: Bool = true,
        includeHistory: Bool = true,
        includeTracking: Bool = true,
        includeExtensionRepos: Bool = true,
        includeSettings: Bool = true
    ) {
        self.includeManga = includeManga
        self.includeChapters = includeChapters
        self.includeCategories = includeCategories
        self.includeHistory = includeHistory
        self.includeTracking = includeTracking
        self.includeExtensionRepos = includeExtensionRepos
        self.includeSettings = includeSettings
    }
}

/// Preview metadata computed before modifying local SQLite data.
public struct BackupPreviewSummary: Sendable, Equatable {
    public let format: BackupFormat
    public let createdAt: Date?
    public let appVersion: String?
    public let mangaCount: Int
    public let chapterCount: Int
    public let categoryCount: Int
    public let historyCount: Int
    public let trackingCount: Int
    public let repoCount: Int
    public let unmappedSources: [String]
}

/// Summary report returned after completing a backup restore or import.
public struct BackupImportReport: Sendable, Equatable {
    public let format: BackupFormat
    public let mode: BackupRestoreMode
    public let importedManga: Int
    public let importedChapters: Int
    public let importedCategories: Int
    public let importedHistory: Int
    public let importedTrackers: Int
    public let importedRepos: Int
    public let unmappedSources: [String]
    public let warnings: [String]
}

/// Portable human-readable JSON library export format (`shiori-library-v1.json`).
public struct PortableLibraryExportV1: Sendable, Codable, Equatable {
    public struct Entry: Sendable, Codable, Equatable {
        public let sourceID: String
        public let url: String
        public let title: String
        public let author: String?
        public let status: Int
        public let isFavorite: Bool
        public let categories: [String]
        public let readChapters: Int
        public let totalChapters: Int
        public let trackers: [TrackerRef]
    }

    public struct TrackerRef: Sendable, Codable, Equatable {
        public let serviceID: String
        public let remoteMediaID: String
        public let status: Int
        public let lastChapterRead: Double
        public let score: Double
    }

    public let version: Int
    public let createdAt: Date
    public let appVersion: String
    public let entries: [Entry]
}

/// Internal canonical representation decoded from `.shioribk`, `.tachibk`, or portable JSON.
struct BackupPayload: Sendable {
    struct CategoryItem: Sendable {
        var name: String
        var sortOrder: Int64
    }

    struct SourceItem: Sendable {
        var id: String
        var name: String
        var lang: String
        var baseURL: String?
        var isEnabled: Bool
    }

    struct RepoItem: Sendable {
        var url: String
        var name: String?
    }

    struct ChapterItem: Sendable {
        var url: String
        var name: String
        var chapterNumber: Double
        var scanlator: String?
        var dateUploadedMs: Int64
        var dateFetchedMs: Int64
        var sourceOrder: Int64
        var isRead: Bool
        var isBookmarked: Bool
        var lastPageRead: Int64
    }

    struct HistoryItem: Sendable {
        var chapterURL: String
        var lastReadMs: Int64
        var durationSeconds: Int64
    }

    struct TrackingItem: Sendable {
        var serviceID: String
        var remoteMediaID: String
        var title: String
        var remoteURL: String?
        var status: Int
        var lastChapterRead: Double
        var totalChapters: Int?
        var score: Double
        var startedAtMs: Int64
        var finishedAtMs: Int64
    }

    struct MangaItem: Sendable {
        var sourceID: String
        var url: String
        var title: String
        var altTitles: [String] = []
        var author: String?
        var artist: String?
        var description: String?
        var genres: [String] = []
        var status: Int = 0
        var thumbnailURL: String?
        var isFavorite: Bool = true
        var dateAddedMs: Int64 = 0
        var readingModeOverride: Int = -1
        var categoryOrders: [Int64] = []
        var chapters: [ChapterItem] = []
        var history: [HistoryItem] = []
        var tracking: [TrackingItem] = []
    }

    var format: BackupFormat
    var schemaVersion: Int
    var createdAtMs: Int64
    var appVersion: String
    var categories: [CategoryItem] = []
    var sources: [SourceItem] = []
    var repos: [RepoItem] = []
    var manga: [MangaItem] = []
    var preferences: [String: String] = [:]
    var unmappedSources: [String] = []
    var warnings: [String] = []
}
