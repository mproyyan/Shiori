import Foundation
import GRDB
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("Database Migrations & Constraints")
struct DatabaseMigrationTests {
    @Test("Seeds reserved local and fixture sources on v1_initial")
    func seedsReservedSources() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: manager)

        let local = try await sourceRepo.fetchSource(id: "local")
        let fixture = try await sourceRepo.fetchSource(id: "fixture")

        #expect(local?.name == "Local Source")
        #expect(local?.lang == "all")
        #expect(fixture?.name == "Demo Fixtures")
        #expect(fixture?.isEnabled == true)
    }

    @Test("Enforces UNIQUE(source_id, url) on manga and UNIQUE(manga_id, url) on chapter")
    func uniqueConstraints() async throws {
        let manager = try DatabaseManager.makeInMemory()
        try await manager.writer.write { db in
            var m1 = MangaRecord(domain: Manga(sourceID: "fixture", url: "/dup", title: "One"))
            try m1.insert(db)
            let mangaID = try #require(m1.id)

            var m2 = MangaRecord(domain: Manga(sourceID: "fixture", url: "/dup", title: "Two"))
            #expect(throws: DatabaseError.self) {
                try m2.insert(db)
            }

            var c1 = ChapterRecord(domain: Chapter(mangaID: mangaID, url: "/ch-1", name: "Ch 1"))
            try c1.insert(db)
            var c2 = ChapterRecord(domain: Chapter(mangaID: mangaID, url: "/ch-1", name: "Ch 1 Dup"))
            #expect(throws: DatabaseError.self) {
                try c2.insert(db)
            }
        }
    }

    @Test("Cascades delete from manga to chapters, category links, and reading history")
    func foreignKeyCascade() async throws {
        let manager = try DatabaseManager.makeInMemory()
        try await manager.writer.write { db in
            var manga = MangaRecord(domain: Manga(sourceID: "fixture", url: "/cascade", title: "Cascade Test"))
            try manga.insert(db)
            let mangaID = try #require(manga.id)

            var chapter = ChapterRecord(domain: Chapter(mangaID: mangaID, url: "/cascade/1", name: "Ch 1"))
            try chapter.insert(db)
            let chapterID = try #require(chapter.id)

            var cat = CategoryRecord(domain: ShioriCore.Category(name: "Temp"))
            try cat.insert(db)
            let catID = try #require(cat.id)

            try MangaCategoryRecord(mangaID: mangaID, categoryID: catID).insert(db)
            try db.execute(
                sql: "INSERT INTO reading_history (manga_id, chapter_id, last_read_at) VALUES (?, ?, ?)",
                arguments: [mangaID, chapterID, Date.now.timeIntervalSince1970]
            )

            try db.execute(sql: "DELETE FROM manga WHERE id = ?", arguments: [mangaID])

            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM chapter") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM manga_category") == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM reading_history") == 0)
            // Category itself survives manga deletion.
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM category") == 1)
        }
    }

    @Test("Re-running migrator is idempotent")
    func migratorIsIdempotent() throws {
        let manager = try DatabaseManager.makeInMemory()
        try DatabaseManager.makeMigrator().migrate(manager.writer)
    }
}
