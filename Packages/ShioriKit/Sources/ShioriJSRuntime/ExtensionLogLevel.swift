import Foundation

/// Severity level captured from extension `console.*` logging calls.
public enum ExtensionLogLevel: String, Sendable, Equatable, Codable {
    case debug
    case log
    case info
    case warn
    case error
}
