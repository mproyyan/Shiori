import Foundation

/// Controls whether migration removes the old source entry from the library or keeps both.
public enum MigrationMode: String, Sendable, Codable, Equatable, Hashable {
    case migrate
    case copy
}

/// User-selected data transfer options when migrating a manga to another source.
public struct MigrationOptions: Sendable, Codable, Equatable, Hashable {
    public var mode: MigrationMode
    public var transferChapters: Bool
    public var transferCategories: Bool
    public var transferTrackers: Bool
    public var transferSettings: Bool
    public var deleteOldDownloads: Bool

    public init(
        mode: MigrationMode = .migrate,
        transferChapters: Bool = true,
        transferCategories: Bool = true,
        transferTrackers: Bool = true,
        transferSettings: Bool = true,
        deleteOldDownloads: Bool = false
    ) {
        self.mode = mode
        self.transferChapters = transferChapters
        self.transferCategories = transferCategories
        self.transferTrackers = transferTrackers
        self.transferSettings = transferSettings
        self.deleteOldDownloads = deleteOldDownloads
    }
}
