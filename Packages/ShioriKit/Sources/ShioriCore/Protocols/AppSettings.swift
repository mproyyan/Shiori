import Foundation

/// Global non-secret user preferences stored via `AppSettingsStore`.
public struct AppSettings: Sendable, Equatable, Codable {
    public var defaultReadingMode: ReadingMode
    public var libraryDisplayMode: LibraryDisplayMode
    public var downloadsWiFiOnly: Bool
    public var showNSFWExtensions: Bool
    public var storageSafetyReserveBytes: Int64

    public init(
        defaultReadingMode: ReadingMode = .rightToLeft,
        libraryDisplayMode: LibraryDisplayMode = .compactGrid,
        downloadsWiFiOnly: Bool = true,
        showNSFWExtensions: Bool = false,
        storageSafetyReserveBytes: Int64 = 500 * 1024 * 1024
    ) {
        self.defaultReadingMode = defaultReadingMode
        self.libraryDisplayMode = libraryDisplayMode
        self.downloadsWiFiOnly = downloadsWiFiOnly
        self.showNSFWExtensions = showNSFWExtensions
        self.storageSafetyReserveBytes = storageSafetyReserveBytes
    }
}
