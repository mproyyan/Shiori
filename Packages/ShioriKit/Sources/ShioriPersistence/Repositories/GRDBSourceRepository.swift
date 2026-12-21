import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `SourceRepository`.
public struct GRDBSourceRepository: SourceRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeSources(includeDisabled: Bool) -> AsyncThrowingStream<[MangaSource], Error> {
        let observation = ValueObservation.tracking { db -> [MangaSource] in
            var request = MangaSourceRecord.order(Column("is_pinned").desc, Column("name").collating(.nocase).asc)
            if !includeDisabled {
                request = request.filter(Column("is_enabled") == true)
            }
            return try request.fetchAll(db).map { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchSource(id: String) async throws -> MangaSource? {
        try await writer.read { db in
            try MangaSourceRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    public func upsertSource(_ source: MangaSource) async throws {
        try await writer.write { db in
            let record = MangaSourceRecord(domain: source)
            try record.save(db)
        }
    }

    public func setEnabled(sourceID: String, isEnabled: Bool) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE manga_source SET is_enabled = ? WHERE id = ?",
                arguments: [isEnabled, sourceID]
            )
        }
    }

    public func setPinned(sourceID: String, isPinned: Bool) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE manga_source SET is_pinned = ? WHERE id = ?",
                arguments: [isPinned, sourceID]
            )
        }
    }
}
