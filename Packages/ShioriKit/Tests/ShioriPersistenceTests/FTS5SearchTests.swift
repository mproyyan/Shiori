import Foundation
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("FTS5 Search & Sanitizer")
struct FTS5SearchTests {
    @Test("Sanitizer strips FTS5 syntax characters and produces safe prefix query")
    func sanitizeInput() {
        #expect(FTSQuerySanitizer.sanitize("   ") == nil)
        #expect(FTSQuerySanitizer.sanitize("one piece") == "\"one\"* \"piece\"*")
        #expect(FTSQuerySanitizer.sanitize("a:b* \"()^ -+") == "\"a\"* \"b\"*")
    }

    @Test("Matches titles, altTitles, author, artist, and genres with diacritic folding")
    func diacriticAndMetadataSearch() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let repo = GRDBMangaRepository(databaseManager: manager)

        _ = try await repo.upsertManga(Manga(
            sourceID: "fixture",
            url: "/cafe",
            title: "Café of Echoes",
            altTitles: ["Shōnen Stories"],
            author: "Clara Moreau",
            artist: "Ren Sato",
            genres: ["Slice of Life", "Mystery"],
            isFavorite: true
        ))

        func search(_ text: String) async throws -> [LibraryMangaSummary] {
            var result: [LibraryMangaSummary] = []
            for try await batch in repo.observeLibrary(query: LibraryQuery(searchText: text)) {
                result = batch
                break
            }
            return result
        }

        #expect(try await search("cafe").count == 1)
        #expect(try await search("shonen").count == 1)
        #expect(try await search("moreau").count == 1)
        #expect(try await search("sato").count == 1)
        #expect(try await search("myst").count == 1)
        #expect(try await search("a:b* \"()^").isEmpty)
    }

    @Test("Triggers keep manga_fts synchronized on update and delete")
    func triggersSyncOnUpdateAndDelete() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let repo = GRDBMangaRepository(databaseManager: manager)

        let saved = try await repo.upsertManga(Manga(
            sourceID: "fixture",
            url: "/sync",
            title: "Initial Alpha Title",
            isFavorite: true
        ))

        var updated = saved
        updated.title = "Renamed Beta Saga"
        _ = try await repo.upsertManga(updated)

        func search(_ text: String) async throws -> [LibraryMangaSummary] {
            var result: [LibraryMangaSummary] = []
            for try await batch in repo.observeLibrary(query: LibraryQuery(searchText: text)) {
                result = batch
                break
            }
            return result
        }

        #expect(try await search("alpha").isEmpty)
        #expect(try await search("beta").count == 1)

        try await manager.writer.write { db in
            try db.execute(sql: "DELETE FROM manga WHERE id = ?", arguments: [saved.id])
        }
        #expect(try await search("beta").isEmpty)
    }
}
