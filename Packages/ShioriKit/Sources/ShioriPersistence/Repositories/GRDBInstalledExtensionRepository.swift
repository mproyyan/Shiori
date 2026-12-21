import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `InstalledExtensionRepository`.
public struct GRDBInstalledExtensionRepository: InstalledExtensionRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeInstalledExtensions() -> AsyncThrowingStream<[InstalledExtension], Error> {
        let observation = ValueObservation.tracking { db -> [InstalledExtension] in
            try InstalledExtensionRecord
                .order(Column("lang").asc, Column("name").collating(.nocase).asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchInstalledExtensions() async throws -> [InstalledExtension] {
        try await writer.read { db in
            try InstalledExtensionRecord
                .order(Column("lang").asc, Column("name").collating(.nocase).asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func fetchInstalledExtension(id: String) async throws -> InstalledExtension? {
        try await writer.read { db in
            try InstalledExtensionRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    public func upsertInstalledExtension(_ ext: InstalledExtension, syncSource: Bool) async throws {
        try await writer.write { db in
            let record = InstalledExtensionRecord(domain: ext)
            try record.save(db)

            if syncSource {
                let existingPinned = try Bool.fetchOne(
                    db,
                    sql: "SELECT is_pinned FROM manga_source WHERE id = ?",
                    arguments: [ext.id]
                ) ?? false

                let sourceRecord = MangaSourceRecord(
                    domain: MangaSource(
                        id: ext.id,
                        name: ext.name,
                        lang: ext.lang,
                        baseURL: ext.baseURL,
                        isNSFW: ext.isNSFW,
                        supportsLatest: ext.supportsLatest,
                        versionName: ext.versionName,
                        versionCode: ext.versionCode,
                        isEnabled: ext.isEnabled,
                        isPinned: existingPinned
                    )
                )
                try sourceRecord.save(db)
            }
        }
    }

    public func setEnabled(extensionID: String, isEnabled: Bool) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE installed_extension SET is_enabled = ?, updated_at = ? WHERE id = ?",
                arguments: [isEnabled, Date().timeIntervalSince1970, extensionID]
            )
            try db.execute(
                sql: "UPDATE manga_source SET is_enabled = ? WHERE id = ?",
                arguments: [isEnabled, extensionID]
            )
        }
    }

    public func deleteInstalledExtension(id: String) async throws {
        try await writer.write { db in
            _ = try InstalledExtensionRecord.deleteOne(db, key: id)
            // Keep manga and chapter rows intact; mark source disabled ("Missing Extension").
            try db.execute(
                sql: "UPDATE manga_source SET is_enabled = 0 WHERE id = ?",
                arguments: [id]
            )
        }
    }

    public func countLibraryManga(forSourceID sourceID: String) async throws -> Int {
        try await writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM manga WHERE source_id = ? AND is_favorite = 1",
                arguments: [sourceID]
            ) ?? 0
        }
    }

    public func appendLog(_ log: PersistedExtensionLog, maxRowsPerExtension: Int = 200) async throws {
        try await writer.write { db in
            var record = ExtensionLogRecord(domain: log)
            try record.insert(db)

            let cap = max(1, maxRowsPerExtension)
            try db.execute(
                sql: """
                    DELETE FROM extension_log
                    WHERE extension_id = ?
                      AND id NOT IN (
                          SELECT id FROM extension_log
                          WHERE extension_id = ?
                          ORDER BY created_at DESC, id DESC
                          LIMIT ?
                      )
                    """,
                arguments: [log.extensionID, log.extensionID, cap]
            )
        }
    }

    public func fetchLogs(extensionID: String, limit: Int = 100) async throws -> [PersistedExtensionLog] {
        try await writer.read { db in
            try ExtensionLogRecord
                .filter(Column("extension_id") == extensionID)
                .order(Column("created_at").desc, Column("id").desc)
                .limit(max(1, limit))
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func clearLogs(extensionID: String) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "DELETE FROM extension_log WHERE extension_id = ?",
                arguments: [extensionID]
            )
        }
    }
}
