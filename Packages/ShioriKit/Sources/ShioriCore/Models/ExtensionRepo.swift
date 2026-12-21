import Foundation

/// Metadata describing a user-added static extension repository (`index.min.json`).
public struct ExtensionRepo: Identifiable, Sendable, Equatable, Hashable, Codable {
    public var id: Int64?
    public var url: String
    public var name: String?
    public var description: String?
    public var websiteURL: String?
    public var issueURL: String?
    public var signingKey: String?
    public var lastFetchedAt: Date?
    public var lastError: String?
    public var extensionCount: Int
    public var isEnabled: Bool
    public var etag: String?

    public init(
        id: Int64? = nil,
        url: String,
        name: String? = nil,
        description: String? = nil,
        websiteURL: String? = nil,
        issueURL: String? = nil,
        signingKey: String? = nil,
        lastFetchedAt: Date? = nil,
        lastError: String? = nil,
        extensionCount: Int = 0,
        isEnabled: Bool = true,
        etag: String? = nil
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.description = description
        self.websiteURL = websiteURL
        self.issueURL = issueURL
        self.signingKey = signingKey
        self.lastFetchedAt = lastFetchedAt
        self.lastError = lastError
        self.extensionCount = extensionCount
        self.isEnabled = isEnabled
        self.etag = etag
    }
}
