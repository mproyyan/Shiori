import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `ExtensionRepoRepository`.
public struct GRDBExtensionRepoRepository: ExtensionRepoRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeRepos() -> AsyncThrowingStream<[ExtensionRepo], Error> {
        let observation = ValueObservation.tracking { db -> [ExtensionRepo] in
            try ExtensionRepoRecord
                .order(Column("name").collating(.nocase).asc, Column("url").asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchRepos() async throws -> [ExtensionRepo] {
        try await writer.read { db in
            try ExtensionRepoRecord
                .order(Column("name").collating(.nocase).asc, Column("url").asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func fetchRepo(id: Int64) async throws -> ExtensionRepo? {
        try await writer.read { db in
            try ExtensionRepoRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    public func fetchRepo(url: String) async throws -> ExtensionRepo? {
        try await writer.read { db in
            try ExtensionRepoRecord
                .filter(Column("url") == url)
                .fetchOne(db)?
                .toDomain()
        }
    }

    public func upsertRepo(_ repo: ExtensionRepo) async throws -> ExtensionRepo {
        try await writer.write { db in
            var record = ExtensionRepoRecord(domain: repo)
            if record.id == nil,
               let existing = try ExtensionRepoRecord.filter(Column("url") == record.url).fetchOne(db) {
                record.id = existing.id
            }
            try record.save(db)
            return record.toDomain()
        }
    }

    public func deleteRepo(id: Int64) async throws {
        try await writer.write { db in
            _ = try ExtensionRepoRecord.deleteOne(db, key: id)
        }
    }
}
