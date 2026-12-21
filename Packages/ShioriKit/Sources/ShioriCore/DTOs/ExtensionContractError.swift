import Foundation

/// Errors raised when validating an extension manifest or API version compatibility.
public enum ExtensionContractError: Error, Sendable, Equatable, LocalizedError {
    case invalidAPIVersion(String)
    case incompatibleAPIVersion(required: String, supported: String)
    case missingPublishedArtifactFields(extensionID: String)

    public var errorDescription: String? {
        switch self {
        case .invalidAPIVersion(let value):
            String(localized: "Invalid extension API version: \(value)")
        case .incompatibleAPIVersion(let required, let supported):
            String(localized: "Extension requires API \(required), but this app supports \(supported).")
        case .missingPublishedArtifactFields(let extensionID):
            String(localized: "Published manifest for \(extensionID) is missing entry, iconUrl, or sha256.")
        }
    }
}
