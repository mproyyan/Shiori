import Foundation
import GRDB
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("Library Scale Benchmark (5k Manga / 100k Chapters)")
struct LibraryPerformanceTests {
    @Test("Library projection and FTS5 search stay <= 100 ms on 5,000 manga / 100,000 chapters")
    func queryPerformanceWithinBudget() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let now = Date.now.timeIntervalSince1970

        try await manager.writer.write { db in
            for i in 1...5_000 {
                try db.execute(
                    sql: """
                        INSERT INTO manga (source_id, url, title, alt_titles_json, author, genres_json, status, is_favorite, date_added)
                        VALUES ('fixture', ?, ?, '[]', ?, '["Action","Fantasy"]', 1, 1, ?)
                        """,
                    arguments: [
                        "/bench/\(i)",
                        i == 2_500 ? "Starlight Odyssey Special" : "Series Number \(i)",
                        "Author \(i % 200)",
                        now - Double(i)
                    ]
                )
                let mangaID = db.lastInsertedRowID

                for c in 1...20 {
                    try db.execute(
                        sql: """
                            INSERT INTO chapter (manga_id, url, name, chapter_number, date_fetched, source_order, is_read)
                            VALUES (?, ?, ?, ?, ?, ?, ?)
                            """,
                        arguments: [
                            mangaID,
                            "/bench/\(i)/\(c)",
                            "Chapter \(c)",
                            Double(c),
                            now,
                            c,
                            c <= 10 ? 1 : 0
                        ]
                    )
                }
            }
        }

        let clock = ContinuousClock()

        let listDuration = try await clock.measure {
            _ = try await manager.writer.read { db in
                try GRDBMangaRepository.fetchLibrarySummaries(in: db, query: LibraryQuery())
            }
        }

        let searchDuration = try await clock.measure {
            let results = try await manager.writer.read { db in
                try GRDBMangaRepository.fetchLibrarySummaries(in: db, query: LibraryQuery(searchText: "starlight"))
            }
            #expect(results.count == 1)
        }

        #expect(listDuration <= .milliseconds(100), "Library query took \(listDuration)")
        #expect(searchDuration <= .milliseconds(100), "FTS5 search took \(searchDuration)")
    }

    @Test("EXPLAIN QUERY PLAN uses indexes on hot queries and maintenance prunes only stale previews")
    func explainQueryPlanAndMaintenance() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let maintenance = DatabaseMaintenance(databaseManager: manager)
        let now = Date.now.timeIntervalSince1970
        let staleTime = now - (45 * 86_400)

        try await manager.writer.write { db in
            // Seed enough rows + ANALYZE so SQLite's planner selects indexes realistically.
            for i in 1...250 {
                try db.execute(
                    sql: """
                        INSERT INTO manga (source_id, url, title, alt_titles_json, genres_json, status, is_favorite, date_added, last_viewed_at)
                        VALUES ('fixture', ?, ?, '[]', '[]', 1, 1, ?, ?)
                        """,
                    arguments: ["/plan/\(i)", "Fav \(i)", now - Double(i), now]
                )
                let mID = db.lastInsertedRowID
                for c in 1...5 {
                    try db.execute(
                        sql: """
                            INSERT INTO chapter (manga_id, url, name, chapter_number, date_fetched, source_order, is_read, is_downloaded)
                            VALUES (?, ?, ?, ?, ?, ?, 0, ?)
                            """,
                        arguments: [mID, "/plan/\(i)/\(c)", "Ch \(c)", Double(c), now - Double(c), c, c == 1 ? 1 : 0]
                    )
                }
            }

            // Stale non-favorite preview -> MUST be pruned.
            try db.execute(
                sql: "INSERT INTO manga (source_id, url, title, is_favorite, last_viewed_at) VALUES ('fixture', '/stale/plain', 'Stale Plain', 0, ?)",
                arguments: [staleTime]
            )
            // Stale non-favorite linked to history -> MUST be kept.
            try db.execute(
                sql: "INSERT INTO manga (source_id, url, title, is_favorite, last_viewed_at) VALUES ('fixture', '/stale/history', 'Stale History', 0, ?)",
                arguments: [staleTime]
            )
            let histMangaID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO chapter (manga_id, url, name, chapter_number, date_fetched, source_order) VALUES (?, '/stale/history/1', 'Ch 1', 1, ?, 0)",
                arguments: [histMangaID, staleTime]
            )
            let histChapterID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO reading_history (manga_id, chapter_id, last_read_at) VALUES (?, ?, ?)",
                arguments: [histMangaID, histChapterID, staleTime]
            )
            // Stale non-favorite with downloaded chapter -> MUST be kept.
            try db.execute(
                sql: "INSERT INTO manga (source_id, url, title, is_favorite, last_viewed_at) VALUES ('fixture', '/stale/dl', 'Stale DL', 0, ?)",
                arguments: [staleTime]
            )
            let dlMangaID = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO chapter (manga_id, url, name, chapter_number, date_fetched, source_order, is_downloaded) VALUES (?, '/stale/dl/1', 'Ch 1', 1, ?, 0, 1)",
                arguments: [dlMangaID, staleTime]
            )

            try db.execute(sql: "ANALYZE")
        }

        // Verify PRAGMA quick_check & optimize.
        #expect(try await maintenance.runQuickCheck() == ["ok"])
        try await maintenance.runOptimize()

        // Verify index utilization on hot queries.
        let updatesPlan = try await maintenance.explainQueryPlan(
            sql: "SELECT * FROM chapter WHERE date_fetched IS NOT NULL ORDER BY date_fetched DESC LIMIT 50"
        )
        #expect(updatesPlan.contains(where: { $0.contains("idx_chapter_updates_recent") }))

        let historyPlan = try await maintenance.explainQueryPlan(
            sql: "SELECT * FROM reading_history ORDER BY last_read_at DESC LIMIT 50"
        )
        #expect(historyPlan.contains(where: { $0.contains("idx_history_last_read") }))

        let downloadedPlan = try await maintenance.explainQueryPlan(
            sql: "SELECT * FROM chapter WHERE manga_id = ? AND is_downloaded = 1",
            arguments: [1]
        )
        #expect(downloadedPlan.contains(where: { $0.contains("INDEX") }))

        let ftsPlan = try await maintenance.explainQueryPlan(
            sql: "SELECT rowid FROM manga_fts WHERE manga_fts MATCH 'Fav*'"
        )
        #expect(ftsPlan.contains(where: { $0.contains("VIRTUAL TABLE INDEX") }))

        // Prune stale previews: only /stale/plain should be deleted.
        let pruned = try await maintenance.pruneStalePreviews(olderThanDays: 30, now: Date(timeIntervalSince1970: now))
        #expect(pruned == 1)

        let remainingURLs = try await manager.writer.read { db in
            try String.fetchAll(db, sql: "SELECT url FROM manga WHERE url LIKE '/stale/%' ORDER BY url")
        }
        #expect(remainingURLs == ["/stale/dl", "/stale/history"])
    }
}
