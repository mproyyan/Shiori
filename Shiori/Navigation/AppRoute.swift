import Foundation

/// Type-safe push navigation routes shared across tab stacks.
enum AppRoute: Hashable, Sendable {
    case mangaDetail(mangaID: Int64)
    case sourceCatalog(sourceID: String)
    case globalSearch(initialQuery: String)
    case migrateSource(sourceID: String)
    case migrateSearch(mangaID: Int64)
    case extensionDetail(extensionID: String)
    case extensionRepos
    case downloadQueue
    case downloadStorage
    case categoriesManager
    case duplicateFinder
    case backupSettings
    case trackingSettings
    case localFilesManager
    case diagnostics

    var title: String {
        switch self {
        case .mangaDetail: String(localized: "Manga Detail")
        case .sourceCatalog: String(localized: "Source Catalog")
        case .globalSearch: String(localized: "Global Search")
        case .migrateSource: String(localized: "Migrate")
        case .migrateSearch: String(localized: "Migrate Manga")
        case .extensionDetail: String(localized: "Extension Detail")
        case .extensionRepos: String(localized: "Extension Repositories")
        case .downloadQueue: String(localized: "Downloads")
        case .downloadStorage: String(localized: "Download Storage")
        case .categoriesManager: String(localized: "Categories")
        case .duplicateFinder: String(localized: "Duplicate Finder")
        case .backupSettings: String(localized: "Backup & Restore")
        case .trackingSettings: String(localized: "Tracking")
        case .localFilesManager: String(localized: "Local Files")
        case .diagnostics: String(localized: "Diagnostics")
        }
    }
}
