import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `manga_source` table.
struct MangaSourceRecord: Codable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "manga_source"

    var id: String
    var name: String
    var lang: String
    var baseURL: String?
    var isNSFW: Bool
    var supportsLatest: Bool
    var versionName: String
    var versionCode: Int
    var isEnabled: Bool
    var isPinned: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case lang
        case baseURL = "base_url"
        case isNSFW = "is_nsfw"
        case supportsLatest = "supports_latest"
        case versionName = "version_name"
        case versionCode = "version_code"
        case isEnabled = "is_enabled"
        case isPinned = "is_pinned"
    }

    init(domain: MangaSource) {
        self.id = domain.id
        self.name = domain.name
        self.lang = domain.lang
        self.baseURL = domain.baseURL
        self.isNSFW = domain.isNSFW
        self.supportsLatest = domain.supportsLatest
        self.versionName = domain.versionName
        self.versionCode = domain.versionCode
        self.isEnabled = domain.isEnabled
        self.isPinned = domain.isPinned
    }

    func toDomain() -> MangaSource {
        MangaSource(
            id: id,
            name: name,
            lang: lang,
            baseURL: baseURL,
            isNSFW: isNSFW,
            supportsLatest: supportsLatest,
            versionName: versionName,
            versionCode: versionCode,
            isEnabled: isEnabled,
            isPinned: isPinned
        )
    }
}
