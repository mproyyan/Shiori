import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `installed_extension` table.
struct InstalledExtensionRecord: Codable, Sendable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "installed_extension"

    var id: String
    var repoID: Int64?
    var name: String
    var versionName: String
    var versionCode: Int
    var apiVersion: String
    var lang: String
    var baseURL: String?
    var isNSFW: Bool
    var supportsLatest: Bool
    var allowInsecureHTTP: Bool
    var sha256: String
    var bundleRelativePath: String
    var iconRelativePath: String?
    var isEnabled: Bool
    var issueURL: String?
    var changelog: String?
    var authorsJSON: String
    var installedAt: Double
    var updatedAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case repoID = "repo_id"
        case name
        case versionName = "version_name"
        case versionCode = "version_code"
        case apiVersion = "api_version"
        case lang
        case baseURL = "base_url"
        case isNSFW = "is_nsfw"
        case supportsLatest = "supports_latest"
        case allowInsecureHTTP = "allow_insecure_http"
        case sha256
        case bundleRelativePath = "bundle_rel_path"
        case iconRelativePath = "icon_rel_path"
        case isEnabled = "is_enabled"
        case issueURL = "issue_url"
        case changelog
        case authorsJSON = "authors_json"
        case installedAt = "installed_at"
        case updatedAt = "updated_at"
    }

    init(domain: InstalledExtension) {
        self.id = domain.id
        self.repoID = domain.repoID
        self.name = domain.name
        self.versionName = domain.versionName
        self.versionCode = domain.versionCode
        self.apiVersion = domain.apiVersion
        self.lang = domain.lang
        self.baseURL = domain.baseURL
        self.isNSFW = domain.isNSFW
        self.supportsLatest = domain.supportsLatest
        self.allowInsecureHTTP = domain.allowInsecureHTTP
        self.sha256 = domain.sha256
        self.bundleRelativePath = domain.bundleRelativePath
        self.iconRelativePath = domain.iconRelativePath
        self.isEnabled = domain.isEnabled
        self.issueURL = domain.issueURL
        self.changelog = domain.changelog
        self.authorsJSON = Self.encodeAuthors(domain.authors)
        self.installedAt = domain.installedAt.timeIntervalSince1970
        self.updatedAt = domain.updatedAt.timeIntervalSince1970
    }

    func toDomain() -> InstalledExtension {
        InstalledExtension(
            id: id,
            repoID: repoID,
            name: name,
            versionName: versionName,
            versionCode: versionCode,
            apiVersion: apiVersion,
            lang: lang,
            baseURL: baseURL,
            isNSFW: isNSFW,
            supportsLatest: supportsLatest,
            allowInsecureHTTP: allowInsecureHTTP,
            sha256: sha256,
            bundleRelativePath: bundleRelativePath,
            iconRelativePath: iconRelativePath,
            isEnabled: isEnabled,
            issueURL: issueURL,
            changelog: changelog,
            authors: Self.decodeAuthors(authorsJSON),
            installedAt: Date(timeIntervalSince1970: installedAt),
            updatedAt: Date(timeIntervalSince1970: updatedAt)
        )
    }

    private static func encodeAuthors(_ authors: [String]) -> String {
        guard let data = try? JSONEncoder().encode(authors),
              let string = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return string
    }

    private static func decodeAuthors(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let authors = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return authors
    }
}
