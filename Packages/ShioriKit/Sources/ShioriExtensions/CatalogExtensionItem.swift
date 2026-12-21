import Foundation
import ShioriCore

/// Resolved extension entry discovered from a repository index.
public struct CatalogExtensionItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let manifest: ExtensionManifestDTO
    public let repoID: Int64
    public let repoName: String
    public let repoURL: String
    public let repoIssueURL: String?
    public let resolvedBundleURL: URL
    public let resolvedIconURL: URL?
    public let isCompatible: Bool
    public let incompatibilityReason: String?

    public init(
        manifest: ExtensionManifestDTO,
        repoID: Int64,
        repoName: String,
        repoURL: String,
        repoIssueURL: String? = nil,
        resolvedBundleURL: URL,
        resolvedIconURL: URL? = nil,
        isCompatible: Bool,
        incompatibilityReason: String? = nil
    ) {
        self.id = "\(repoID)::\(manifest.id)"
        self.manifest = manifest
        self.repoID = repoID
        self.repoName = repoName
        self.repoURL = repoURL
        self.repoIssueURL = repoIssueURL
        self.resolvedBundleURL = resolvedBundleURL
        self.resolvedIconURL = resolvedIconURL
        self.isCompatible = isCompatible
        self.incompatibilityReason = incompatibilityReason
    }
}
