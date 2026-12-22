import Foundation
import ShioriCore

/// Errors raised by external tracker API clients and sync operations.
public enum TrackerError: Error, Sendable, Equatable, LocalizedError {
    case notAuthenticated(TrackerServiceID)
    case invalidCredentials
    case unauthorized
    case rateLimited
    case networkFailure(String)
    case invalidResponse(String)
    case clientNotConfigured(TrackerServiceID)

    public var errorDescription: String? {
        switch self {
        case .notAuthenticated(let service):
            "\(service.displayName) account is not connected."
        case .invalidCredentials:
            "Tracker credentials are invalid. Please reconnect your account."
        case .unauthorized:
            "Tracker authorization expired. Please reconnect your account."
        case .rateLimited:
            "Tracker rate limit reached. Please retry shortly."
        case .networkFailure(let detail):
            "Tracker network error: \(detail)"
        case .invalidResponse(let detail):
            "Invalid tracker response: \(detail)"
        case .clientNotConfigured(let service):
            "\(service.displayName) client ID is not configured in Tracking Settings."
        }
    }
}
