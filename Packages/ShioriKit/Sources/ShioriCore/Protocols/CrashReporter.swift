import Foundation

/// Optional crash-reporting and breadcrumb hook; defaults to `NoOpCrashReporter` for privacy-first operation.
public protocol CrashReporter: Sendable {
    func recordNonFatal(_ error: Error, context: [String: String])
    func recordBreadcrumb(_ message: String, category: String)
}

/// Default no-op reporter requiring zero third-party telemetry SDKs.
public struct NoOpCrashReporter: CrashReporter, Sendable {
    public init() {}

    public func recordNonFatal(_ error: Error, context: [String: String] = [:]) {}

    public func recordBreadcrumb(_ message: String, category: String = "app") {}
}
