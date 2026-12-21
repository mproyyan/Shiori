import Foundation

/// Categorized errors surfaced by online manga sources, networking, and page loading.
public enum SourceError: Error, Sendable, Equatable, LocalizedError {
    case offline
    case rateLimited(retryAfterSeconds: TimeInterval?)
    case timeout
    case challengeRequired(url: URL?)
    case httpStatus(code: Int, message: String?)
    case decodingFailed(String)
    case extensionBroken(String)
    case sourceDisabled(sourceID: String)
    case sourceUnavailable(sourceID: String)
    case invalidImageData
    case pageNotFound(Int)

    public var errorDescription: String? {
        switch self {
        case .offline:
            "You appear to be offline. Check your network connection and try again."
        case .rateLimited(let retryAfterSeconds):
            if let retryAfterSeconds, retryAfterSeconds > 0 {
                "Source rate-limited requests. Retry in \(Int(retryAfterSeconds.rounded(.up)))s."
            } else {
                "Source rate-limited requests. Please wait a moment and try again."
            }
        case .timeout:
            "The source took too long to respond."
        case .challengeRequired:
            "This source requires manual verification in WebView."
        case .httpStatus(let code, let message):
            if let message, !message.isEmpty {
                "HTTP \(code): \(message)"
            } else {
                "Source returned HTTP \(code)."
            }
        case .decodingFailed(let detail):
            "Source response could not be parsed: \(detail)"
        case .extensionBroken(let detail):
            "Extension error: \(detail)"
        case .sourceDisabled(let sourceID):
            "Source '\(sourceID)' is disabled."
        case .sourceUnavailable(let sourceID):
            "Source '\(sourceID)' is not installed."
        case .invalidImageData:
            "Received invalid or corrupted image data from source."
        case .pageNotFound(let index):
            "Page \(index + 1) is unavailable."
        }
    }
}
