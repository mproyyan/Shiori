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
}
