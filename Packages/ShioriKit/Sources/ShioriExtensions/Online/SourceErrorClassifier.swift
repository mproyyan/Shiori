import Foundation
import ShioriCore
import ShioriJSRuntime

/// Maps runtime, network, and HTTP errors into categorized `SourceError` values and detects anti-bot challenge responses.
public enum SourceErrorClassifier {
    public static func classify(_ error: Error, requestURL: URL? = nil) -> SourceError {
        if let sourceError = error as? SourceError {
            return sourceError
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            case .timedOut:
                return .timeout
            default:
                return .httpStatus(code: urlError.errorCode, message: urlError.localizedDescription)
            }
        }

        if let runtimeError = error as? RuntimeError {
            switch runtimeError {
            case .timeout:
                return .timeout
            case .decodingFailed(_, let detail):
                return .decodingFailed(detail)
            case .jsException(let message, _, _):
                if let httpCode = extractHTTPStatus(from: message) {
                    if httpCode == 429 {
                        return .rateLimited(retryAfterSeconds: nil)
                    }
                    if httpCode == 403 || httpCode == 503 {
                        return .challengeRequired(url: requestURL)
                    }
                    return .httpStatus(code: httpCode, message: message)
                }
                return .extensionBroken(message)
            case .missingExport(let method):
                return .extensionBroken("Missing exported method '\(method)'.")
            case .workerFaulted(let id):
                return .extensionBroken("Worker '\(id)' is faulted.")
            case .notLoaded(let id):
                return .sourceUnavailable(sourceID: id)
            case .networkBlocked(let reason):
                return .extensionBroken(reason)
            case .challengeRequired(let url, _):
                return .challengeRequired(url: url)
            case .resourceLimitExceeded(let detail):
                return .extensionBroken(detail)
            case .incompatibleAPIVersion(let req, let supported):
                return .extensionBroken("Requires API \(req), host supports \(supported).")
            case .invalidManifest(let detail), .invalidBridgeArguments(let detail):
                return .extensionBroken(detail)
            }
        }

        return .extensionBroken(error.localizedDescription)
    }

    public static func isChallengeResponse(
        statusCode: Int,
        headers: [String: String],
        bodyPreview: String?
    ) -> Bool {
        guard statusCode == 403 || statusCode == 503 else {
            return false
        }

        for (key, value) in headers {
            if key.lowercased() == "cf-mitigated", value.lowercased().contains("challenge") {
                return true
            }
            if key.lowercased() == "server", value.lowercased().contains("ddos-guard") {
                return true
            }
        }

        guard let preview = bodyPreview?.lowercased(), !preview.isEmpty else {
            return false
        }

        let markers = [
            "just a moment...",
            "cf-browser-verification",
            "challenge-platform",
            "__cf_chl_opt",
            "checking your browser before accessing",
            "ddos-guard"
        ]
        return markers.contains { preview.contains($0) }
    }

    private static func extractHTTPStatus(from message: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\bHTTP\s+(\d{3})\b"#) else {
            return nil
        }
        let range = NSRange(message.startIndex..<message.endIndex, in: message)
        guard let match = regex.firstMatch(in: message, range: range),
              match.numberOfRanges > 1,
              let codeRange = Range(match.range(at: 1), in: message) else {
            return nil
        }
        return Int(message[codeRange])
    }
}
