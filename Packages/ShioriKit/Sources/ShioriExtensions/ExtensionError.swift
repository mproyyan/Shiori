import Foundation

/// Errors raised by `ShioriExtensions` during repository fetching, validation, installation, and updates.
public enum ExtensionError: Error, Sendable, Equatable, LocalizedError {
    case invalidRepoURL(String)
    case duplicateRepo(String)
    case unsupportedIndexVersion(Int)
    case invalidIndexSchema(String)
    case networkFailure(String)
    case missingArtifactField(extensionID: String, field: String)
    case incompatibleExtension(String)
    case checksumMismatch(expected: String, actual: String)
    case bundleTooLarge(actualBytes: Int, maxBytes: Int)
    case dryRunFailed(String)
    case installFailed(String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRepoURL(let detail):
            "Invalid repository URL: \(detail)"
        case .duplicateRepo(let url):
            "Repository already exists: \(url)"
        case .unsupportedIndexVersion(let version):
            "Unsupported repository index version: \(version)."
        case .invalidIndexSchema(let detail):
            "Invalid repository index: \(detail)"
        case .networkFailure(let detail):
            "Network error: \(detail)"
        case .missingArtifactField(let extensionID, let field):
            "Extension '\(extensionID)' is missing required field '\(field)'."
        case .incompatibleExtension(let detail):
            "Incompatible extension: \(detail)"
        case .checksumMismatch(let expected, let actual):
            "SHA-256 verification failed. Expected \(expected), got \(actual)."
        case .bundleTooLarge(let actualBytes, let maxBytes):
            "Extension bundle (\(actualBytes) bytes) exceeds maximum allowed size of \(maxBytes) bytes."
        case .dryRunFailed(let detail):
            "Extension failed dry-run validation: \(detail)"
        case .installFailed(let detail):
            "Extension installation failed: \(detail)"
        case .notFound(let detail):
            "Extension resource not found: \(detail)"
        }
    }
}
