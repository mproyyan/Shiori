import Foundation

/// Global non-secret user preferences stored via `AppSettingsStore`.
public struct AppSettings: Sendable, Equatable, Codable {
    public var defaultReadingMode: ReadingMode
    public var libraryDisplayMode: LibraryDisplayMode
    public var downloadsWiFiOnly: Bool
    public var showNSFWExtensions: Bool
    public var storageSafetyReserveBytes: Int64
    public var readerSettings: ReaderSettings
    public var syncSettings: SyncSettings
    public var downloadSettings: DownloadSettings

    public init(
        defaultReadingMode: ReadingMode = .rightToLeft,
        libraryDisplayMode: LibraryDisplayMode = .compactGrid,
        downloadsWiFiOnly: Bool = true,
        showNSFWExtensions: Bool = false,
        storageSafetyReserveBytes: Int64 = 500 * 1024 * 1024,
        readerSettings: ReaderSettings = ReaderSettings(),
        syncSettings: SyncSettings = SyncSettings(),
        downloadSettings: DownloadSettings = DownloadSettings()
    ) {
        self.defaultReadingMode = defaultReadingMode
        self.libraryDisplayMode = libraryDisplayMode
        self.downloadsWiFiOnly = downloadsWiFiOnly
        self.showNSFWExtensions = showNSFWExtensions
        self.storageSafetyReserveBytes = storageSafetyReserveBytes
        self.readerSettings = readerSettings
        self.syncSettings = syncSettings
        self.downloadSettings = downloadSettings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultReadingMode = try container.decodeIfPresent(ReadingMode.self, forKey: .defaultReadingMode) ?? .rightToLeft
        self.libraryDisplayMode = try container.decodeIfPresent(LibraryDisplayMode.self, forKey: .libraryDisplayMode) ?? .compactGrid
        self.downloadsWiFiOnly = try container.decodeIfPresent(Bool.self, forKey: .downloadsWiFiOnly) ?? true
        self.showNSFWExtensions = try container.decodeIfPresent(Bool.self, forKey: .showNSFWExtensions) ?? false
        self.storageSafetyReserveBytes = try container.decodeIfPresent(Int64.self, forKey: .storageSafetyReserveBytes) ?? (500 * 1024 * 1024)
        self.readerSettings = try container.decodeIfPresent(ReaderSettings.self, forKey: .readerSettings) ?? ReaderSettings()
        self.syncSettings = try container.decodeIfPresent(SyncSettings.self, forKey: .syncSettings) ?? SyncSettings()
        self.downloadSettings = try container.decodeIfPresent(DownloadSettings.self, forKey: .downloadSettings) ?? DownloadSettings()
    }
}
