import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `CategoryRepository`.
public struct GRDBCategoryRepository: CategoryRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeCategories() -> AsyncThrowingStream<[ShioriCore.Category], Error> {
        let observation = ValueObservation.tracking { db -> [ShioriCore.Category] in
            try CategoryRecord
                .order(Column("sort_order").asc, Column("name").collating(.nocase).asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func observeCategoryIDs(forMangaID mangaID: Int64) -> AsyncThrowingStream<Set<Int64>, Error> {
        let observation = ValueObservation.tracking { db -> Set<Int64> in
            let ids = try Int64.fetchAll(
                db,
                sql: "SELECT category_id FROM manga_category WHERE manga_id = ?",
                arguments: [mangaID]
            )
            return Set(ids)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func createCategory(name: String) async throws -> ShioriCore.Category {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CategoryError.emptyName
        }

        return try await writer.write { db in
            let exists = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM category WHERE name = ? COLLATE NOCASE",
                arguments: [trimmed]
            ) ?? 0
            if exists > 0 {
                throw CategoryError.duplicateName(trimmed)
            }

            let nextOrder = (try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM category")) ?? 0
            var record = CategoryRecord(domain: ShioriCore.Category(name: trimmed, sortOrder: nextOrder))
            try record.insert(db)
            return record.toDomain()
        }
    }

    public func renameCategory(id: Int64, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CategoryError.emptyName
        }

        try await writer.write { db in
            let conflict = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM category WHERE name = ? COLLATE NOCASE AND id != ?",
                arguments: [trimmed, id]
            ) ?? 0
            if conflict > 0 {
                throw CategoryError.duplicateName(trimmed)
            }

            try db.execute(sql: "UPDATE category SET name = ? WHERE id = ?", arguments: [trimmed, id])
        }
    }

    public func reorderCategories(orderedIDs: [Int64]) async throws {
        try await writer.write { db in
            for (index, id) in orderedIDs.enumerated() {
                try db.execute(
                    sql: "UPDATE category SET sort_order = ? WHERE id = ?",
                    arguments: [index, id]
                )
            }
        }
    }

    public func deleteCategory(id: Int64) async throws {
        try await writer.write { db in
            // Detach category from any assigned manga explicitly alongside FK cascade; `manga` rows remain intact.
            try db.execute(sql: "DELETE FROM manga_category WHERE category_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM category WHERE id = ?", arguments: [id])
        }
    }

    public func assignCategories(mangaID: Int64, categoryIDs: [Int64]) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM manga_category WHERE manga_id = ?", arguments: [mangaID])
            for categoryID in Set(categoryIDs) {
                try MangaCategoryRecord(mangaID: mangaID, categoryID: categoryID).insert(db)
            }
        }
    }
}
