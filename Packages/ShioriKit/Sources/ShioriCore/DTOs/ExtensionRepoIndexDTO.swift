import Foundation

/// Static extension repository index matching `schemas/repo-index.v1.schema.json`.
public struct ExtensionRepoIndexDTO: Sendable, Equatable, Hashable, Codable {
    public let indexVersion: Int
    public let name: String
    public let description: String?
    public let website: String?
    public let issueURL: String?
    public let updatedAt: String
    public let signature: String?
    public let extensions: [ExtensionManifestDTO]

    public init(
        indexVersion: Int,
        name: String,
        description: String? = nil,
        website: String? = nil,
        issueURL: String? = nil,
        updatedAt: String,
        signature: String? = nil,
        extensions: [ExtensionManifestDTO]
    ) {
        self.indexVersion = indexVersion
        self.name = name
        self.description = description
        self.website = website
        self.issueURL = issueURL
        self.updatedAt = updatedAt
        self.signature = signature
        self.extensions = extensions
    }

    private enum CodingKeys: String, CodingKey {
        case indexVersion
        case name
        case description
        case website
        case issueURL = "issueUrl"
        case updatedAt
        case signature
        case extensions
    }
}
