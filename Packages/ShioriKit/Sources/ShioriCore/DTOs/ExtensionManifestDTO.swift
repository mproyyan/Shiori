import Foundation

/// Extension manifest matching `schemas/manifest.v1.schema.json`.
public struct ExtensionManifestDTO: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: String
    public let name: String
    public let versionName: String
    public let versionCode: Int
    public let apiVersion: String
    public let minAppVersion: String
    public let lang: String
    public let nsfw: Bool
    public let supportsLatest: Bool
    public let allowInsecureHTTP: Bool
    public let baseURL: String
    public let entry: String?
    public let iconURL: String?
    public let sha256: String?
    public let authors: [String]
    public let changelog: String
    public let issueURL: String?
    public let deprecated: Bool?
    public let deprecationMessage: String?

    public init(
        id: String,
        name: String,
        versionName: String,
        versionCode: Int,
        apiVersion: String,
        minAppVersion: String,
        lang: String,
        nsfw: Bool,
        supportsLatest: Bool,
        allowInsecureHTTP: Bool,
        baseURL: String,
        entry: String? = nil,
        iconURL: String? = nil,
        sha256: String? = nil,
        authors: [String],
        changelog: String,
        issueURL: String? = nil,
        deprecated: Bool? = nil,
        deprecationMessage: String? = nil
    ) {
        self.id = id
        self.name = name
        self.versionName = versionName
        self.versionCode = versionCode
        self.apiVersion = apiVersion
        self.minAppVersion = minAppVersion
        self.lang = lang
        self.nsfw = nsfw
        self.supportsLatest = supportsLatest
        self.allowInsecureHTTP = allowInsecureHTTP
        self.baseURL = baseURL
        self.entry = entry
        self.iconURL = iconURL
        self.sha256 = sha256
        self.authors = authors
        self.changelog = changelog
        self.issueURL = issueURL
        self.deprecated = deprecated
        self.deprecationMessage = deprecationMessage
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case versionName
        case versionCode
        case apiVersion
        case minAppVersion
        case lang
        case nsfw
        case supportsLatest
        case allowInsecureHTTP
        case baseURL = "baseUrl"
        case entry
        case iconURL = "iconUrl"
        case sha256
        case authors
        case changelog
        case issueURL = "issueUrl"
        case deprecated
        case deprecationMessage
    }
}
