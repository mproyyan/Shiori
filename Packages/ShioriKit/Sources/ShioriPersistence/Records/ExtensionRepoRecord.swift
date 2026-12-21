import Foundation
import GRDB
import ShioriCore

/// GRDB persistence record mapped to the `extension_repo` table.
struct ExtensionRepoRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "extension_repo"

    var id: Int64?
    var url: String
    var name: String?
    var description: String?
    var websiteURL: String?
    var issueURL: String?
    var signingKey: String?
    var lastFetchedAt: Double?
    var lastError: String?
    var extensionCount: Int
    var isEnabled: Bool
    var etag: String?

    enum CodingKeys: String, CodingKey {
        case id
        case url
        case name
        case description
        case websiteURL = "website_url"
        case issueURL = "issue_url"
        case signingKey = "signing_key"
        case lastFetchedAt = "last_fetched_at"
        case lastError = "last_error"
        case extensionCount = "extension_count"
        case isEnabled = "is_enabled"
        case etag
    }

    init(domain: ExtensionRepo) {
        self.id = domain.id
        self.url = domain.url
        self.name = domain.name
        self.description = domain.description
        self.websiteURL = domain.websiteURL
        self.issueURL = domain.issueURL
        self.signingKey = domain.signingKey
        self.lastFetchedAt = domain.lastFetchedAt?.timeIntervalSince1970
        self.lastError = domain.lastError
        self.extensionCount = domain.extensionCount
        self.isEnabled = domain.isEnabled
        self.etag = domain.etag
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }

    func toDomain() -> ExtensionRepo {
        ExtensionRepo(
            id: id,
            url: url,
            name: name,
            description: description,
            websiteURL: websiteURL,
            issueURL: issueURL,
            signingKey: signingKey,
            lastFetchedAt: lastFetchedAt.map { Date(timeIntervalSince1970: $0) },
            lastError: lastError,
            extensionCount: extensionCount,
            isEnabled: isEnabled,
            etag: etag
        )
    }
}
