import Foundation
import OSLog

/// Structured `OSLog` subsystems and `OSSignposter` intervals for local diagnostics and Instruments profiling.
nonisolated enum ShioriLog {
    private static let subsystemPrefix = "com.mproyyan.Shiori"

    static let db = Logger(subsystem: "\(subsystemPrefix).db", category: "persistence")
    static let reader = Logger(subsystem: "\(subsystemPrefix).reader", category: "reader")
    static let downloads = Logger(subsystem: "\(subsystemPrefix).downloads", category: "downloads")
    static let js = Logger(subsystem: "\(subsystemPrefix).js", category: "runtime")
    static let sync = Logger(subsystem: "\(subsystemPrefix).sync", category: "sync")
    static let app = Logger(subsystem: "\(subsystemPrefix).app", category: "lifecycle")

    static let launchSignposter = OSSignposter(logger: app)
}
