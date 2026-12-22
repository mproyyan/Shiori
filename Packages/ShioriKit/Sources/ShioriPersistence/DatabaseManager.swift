import Foundation
import GRDB

/// Owns the GRDB database connection and applies versioned schema migrations.
public final class DatabaseManager: Sendable {
    public let writer: any DatabaseWriter
    public let databaseURL: URL?

    public init(writer: any DatabaseWriter, databaseURL: URL? = nil) throws {
        self.writer = writer
        self.databaseURL = databaseURL
        try Self.makeMigrator().migrate(writer)
    }

    public static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        DatabaseMigrationV1.register(in: &migrator)
        DatabaseMigrationV3Extensions.register(in: &migrator)
        DatabaseMigrationV4Tracking.register(in: &migrator)
        // Appended after v4_tracking so existing on-disk databases remain prefix-compatible.
        DatabaseMigrationV2Downloads.register(in: &migrator)
        DatabaseMigrationV6Indexes.register(in: &migrator)
        return migrator
    }

    /// Creates a WAL-enabled on-disk `DatabasePool` in Application Support.
    public static func makeOnDisk(at url: URL? = nil) throws -> DatabaseManager {
        let resolvedURL: URL
        if let url {
            resolvedURL = url
        } else {
            resolvedURL = URL.applicationSupportDirectory
                .appending(path: "Shiori", directoryHint: .isDirectory)
                .appending(path: "shiori.sqlite")
        }

        let directory = resolvedURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(5.0)
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA synchronous = NORMAL;")
        }

        let pool = try DatabasePool(path: resolvedURL.path(percentEncoded: false), configuration: config)

        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: resolvedURL.path(percentEncoded: false)
        )
        #endif

        return try DatabaseManager(writer: pool, databaseURL: resolvedURL)
    }

    /// Creates an isolated in-memory `DatabaseQueue` for unit tests and benchmarks.
    public static func makeInMemory() throws -> DatabaseManager {
        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(5.0)
        let queue = try DatabaseQueue(configuration: config)
        return try DatabaseManager(writer: queue, databaseURL: nil)
    }
}
