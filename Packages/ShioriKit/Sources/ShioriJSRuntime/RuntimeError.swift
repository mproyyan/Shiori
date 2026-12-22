import Foundation

/// Errors raised by `ShioriJSRuntime` during manifest validation, loading, execution, and bridging.
public enum RuntimeError: Error, Sendable, Equatable, LocalizedError {
    case incompatibleAPIVersion(required: String, supported: String)
    case invalidManifest(String)
    case missingExport(method: String)
    case jsException(message: String, stack: String?, line: Int?)
    case timeout(seconds: TimeInterval)
    case decodingFailed(method: String, detail: String)
    case networkBlocked(reason: String)
    case challengeRequired(url: URL, statusCode: Int)
    case resourceLimitExceeded(String)
    case workerFaulted(extensionID: String)
    case notLoaded(extensionID: String)
    case invalidBridgeArguments(String)

    public var errorDescription: String? {
        switch self {
        case .incompatibleAPIVersion(let required, let supported):
            "Extension requires API \(required), but this runtime supports \(supported)."
        case .invalidManifest(let detail):
            "Invalid extension manifest: \(detail)"
        case .missingExport(let method):
            "Extension does not export required method '\(method)'."
        case .jsException(let message, _, let line):
            if let line {
                "JavaScript error on line \(line): \(message)"
            } else {
                "JavaScript error: \(message)"
            }
        case .timeout(let seconds):
            "Extension execution timed out after \(seconds) seconds."
        case .decodingFailed(let method, let detail):
            "Failed to decode response from '\(method)': \(detail)"
        case .networkBlocked(let reason):
            "Network request blocked: \(reason)"
        case .challengeRequired(let url, let statusCode):
            "HTTP \(statusCode) anti-bot challenge required at \(url.absoluteString)."
        case .resourceLimitExceeded(let detail):
            "Resource limit exceeded: \(detail)"
        case .workerFaulted(let extensionID):
            "Extension worker '\(extensionID)' is faulted and must be reloaded."
        case .notLoaded(let extensionID):
            "Extension '\(extensionID)' is not loaded."
        case .invalidBridgeArguments(let detail):
            "Invalid bridge arguments: \(detail)"
        }
    }
}
