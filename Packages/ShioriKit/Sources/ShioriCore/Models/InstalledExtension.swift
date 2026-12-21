import Foundation

/// Metadata describing a locally installed JavaScript extension package.
public struct InstalledExtension: Identifiable, Sendable, Equatable, Hashable, Codable {
    public let id: String
    public var repoID: Int64?
    public var name: String
    public var versionName: String
    public var versionCode: Int
    public var apiVersion: String
    public var lang: String
    public var baseURL: String?
    public var isNSFW: Bool
    public var supportsLatest: Bool
    public var allowInsecureHTTP: Bool
    public var sha256: String
    public var bundleRelativePath: String
    public var iconRelativePath: String?
    public var isEnabled: Bool
    public var issueURL: String?
    public var changelog: String?
    public var authors: [String]
    public var installedAt: Date
    public var updatedAt: Date

    public init(
        id: String,
        repoID: Int64? = nil,
        name: String,
        versionName: String,
        versionCode: Int,
        apiVersion: String,
        lang: String,
        baseURL: String? = nil,
        isNSFW: Bool = false,
        supportsLatest: Bool = false,
        allowInsecureHTTP: Bool = false,
        sha256: String,
        bundleRelativePath: String,
        iconRelativePath: String? = nil,
        isEnabled: Bool = true,
        issueURL: String? = nil,
        changelog: String? = nil,
        authors: [String] = [],
        installedAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.repoID = repoID
        self.name = name
        self.versionName = versionName
        self.versionCode = versionCode
        self.apiVersion = apiVersion
        self.lang = lang
        self.baseURL = baseURL
        self.isNSFW = isNSFW
        self.supportsLatest = supportsLatest
        self.allowInsecureHTTP = allowInsecureHTTP
        self.sha256 = sha256
        self.bundleRelativePath = bundleRelativePath
        self.iconRelativePath = iconRelativePath
        self.isEnabled = isEnabled
        self.issueURL = issueURL
        self.changelog = changelog
        self.authors = authors
        self.installedAt = installedAt
        self.updatedAt = updatedAt
    }
}
