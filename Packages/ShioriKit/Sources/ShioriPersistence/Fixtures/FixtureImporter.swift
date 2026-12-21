import Foundation
import GRDB
import ShioriCore

/// Idempotent importer seeding sample manga, chapters, categories, history, and procedural PNG covers.
public struct FixtureImporter: Sendable {
    private let writer: any DatabaseWriter
    private let fixturesDirectory: URL

    public init(databaseManager: DatabaseManager, fixturesDirectory: URL? = nil) {
        self.writer = databaseManager.writer
        self.fixturesDirectory = fixturesDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Shiori", directoryHint: .isDirectory)
            .appending(path: "Fixtures", directoryHint: .isDirectory)
    }

    /// Seeds the sample library safely; returns the count of newly inserted manga.
    @discardableResult
    public func importSampleLibrary() async throws -> Int {
        let specs = Self.sampleSpecs
        var coverURLs: [String: String] = [:]

        for spec in specs {
            let fileURL = fixturesDirectory.appending(path: "\(spec.slug).png")
            if !FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                try ProceduralImageGenerator.writeCoverPNG(
                    to: fileURL,
                    primaryRGB: spec.primaryRGB,
                    accentRGB: spec.accentRGB
                )
            }
            coverURLs[spec.slug] = fileURL.absoluteString
        }

        let resolvedCovers = coverURLs
        return try await writer.write { db in
            // Ensure reserved fixture source exists even on custom DB setups.
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO manga_source (id, name, lang, is_nsfw, supports_latest, version_name, version_code, is_enabled, is_pinned)
                    VALUES ('fixture', 'Demo Fixtures', 'en', 0, 0, '1.0.0', 10000, 1, 0)
                    """
            )

            // Seed default sample categories.
            let categoryNames = ["Reading", "Plan to Read", "Completed"]
            var categoryIDs: [String: Int64] = [:]
            for (index, name) in categoryNames.enumerated() {
                if let existingID = try Int64.fetchOne(
                    db,
                    sql: "SELECT id FROM category WHERE name = ? COLLATE NOCASE",
                    arguments: [name]
                ) {
                    categoryIDs[name] = existingID
                } else {
                    var cat = CategoryRecord(domain: ShioriCore.Category(name: name, sortOrder: index))
                    try cat.insert(db)
                    categoryIDs[name] = cat.id
                }
            }

            var insertedManga = 0
            let now = Date.now.timeIntervalSince1970

            for (mangaIndex, spec) in specs.enumerated() {
                let existingMangaID = try Int64.fetchOne(
                    db,
                    sql: "SELECT id FROM manga WHERE source_id = 'fixture' AND url = ?",
                    arguments: [spec.url]
                )

                let mangaID: Int64
                if let existingMangaID {
                    mangaID = existingMangaID
                } else {
                    let recordDate = now - Double((specs.count - mangaIndex) * 86_400)
                    var record = MangaRecord(
                        domain: Manga(
                            sourceID: "fixture",
                            url: spec.url,
                            title: spec.title,
                            altTitles: spec.altTitles,
                            author: spec.author,
                            artist: spec.artist,
                            description: spec.synopsis,
                            genres: spec.genres,
                            status: spec.status,
                            thumbnailURL: resolvedCovers[spec.slug],
                            isFavorite: true,
                            dateAdded: Date(timeIntervalSince1970: recordDate),
                            lastUpdated: Date(timeIntervalSince1970: now),
                            readingModeOverride: spec.readingMode
                        )
                    )
                    try record.insert(db)
                    guard let id = record.id else { continue }
                    mangaID = id
                    insertedManga += 1
                }

                if let categoryID = categoryIDs[spec.categoryName] {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO manga_category (manga_id, category_id) VALUES (?, ?)",
                        arguments: [mangaID, categoryID]
                    )
                }

                // Seed chapters if none exist for this sample manga yet.
                let chapterCount = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM chapter WHERE manga_id = ?",
                    arguments: [mangaID]
                ) ?? 0

                if chapterCount == 0 {
                    for (idx, chapterSpec) in spec.chapters.enumerated() {
                        let uploaded = now - Double((spec.chapters.count - idx) * 172_800)
                        var chapter = ChapterRecord(
                            domain: Chapter(
                                mangaID: mangaID,
                                url: "\(spec.url)/ch-\(idx + 1)",
                                name: chapterSpec.name,
                                chapterNumber: chapterSpec.number,
                                scanlator: chapterSpec.scanlator,
                                dateUploaded: Date(timeIntervalSince1970: uploaded),
                                dateFetched: Date(timeIntervalSince1970: now),
                                sourceOrder: idx,
                                isRead: chapterSpec.isRead,
                                isBookmarked: chapterSpec.isBookmarked,
                                lastPageRead: chapterSpec.lastPageRead,
                                totalPages: chapterSpec.totalPages
                            )
                        )
                        try chapter.insert(db)

                        if let chapterID = chapter.id, let historyOffset = chapterSpec.historyHoursAgo {
                            let readAt = now - historyOffset * 3_600
                            try db.execute(
                                sql: """
                                    INSERT OR IGNORE INTO reading_history (manga_id, chapter_id, last_read_at, session_duration_seconds)
                                    VALUES (?, ?, ?, 420)
                                    """,
                                arguments: [mangaID, chapterID, readAt]
                            )
                        }
                    }
                }
            }

            return insertedManga
        }
    }

    private struct ChapterSpec: Sendable {
        let name: String
        let number: Double
        let scanlator: String?
        let isRead: Bool
        let isBookmarked: Bool
        let lastPageRead: Int
        let totalPages: Int
        let historyHoursAgo: Double?
    }

    private struct MangaSpec: Sendable {
        let slug: String
        let url: String
        let title: String
        let altTitles: [String]
        let author: String
        let artist: String
        let synopsis: String
        let genres: [String]
        let status: MangaStatus
        let readingMode: ReadingMode
        let categoryName: String
        let primaryRGB: (Double, Double, Double)
        let accentRGB: (Double, Double, Double)
        let chapters: [ChapterSpec]
    }

    private static let sampleSpecs: [MangaSpec] = [
        MangaSpec(
            slug: "paper-lantern-chronicles",
            url: "/fixture/paper-lantern-chronicles",
            title: "Paper Lantern Chronicles",
            altTitles: ["Chōchin Monogatari"],
            author: "Hana Takahashi",
            artist: "Hana Takahashi",
            synopsis: "A wandering bookbinder repairs forgotten lanterns across misty coastal towns, uncovering memories sealed inside handmade washi paper.",
            genres: ["Fantasy", "Slice of Life", "Mystery"],
            status: .ongoing,
            readingMode: .rightToLeft,
            categoryName: "Reading",
            primaryRGB: (0.14, 0.25, 0.44),
            accentRGB: (0.93, 0.56, 0.30),
            chapters: [
                ChapterSpec(name: "Chapter 1 — The Harbor Workshop", number: 1, scanlator: "Shiori Demo", isRead: true, isBookmarked: true, lastPageRead: 24, totalPages: 24, historyHoursAgo: 30),
                ChapterSpec(name: "Chapter 2 — Salt & Ink", number: 2, scanlator: "Shiori Demo", isRead: true, isBookmarked: false, lastPageRead: 22, totalPages: 22, historyHoursAgo: 18),
                ChapterSpec(name: "Chapter 3 — Red Cedar Tide", number: 3, scanlator: "Shiori Demo", isRead: false, isBookmarked: true, lastPageRead: 9, totalPages: 26, historyHoursAgo: 2),
                ChapterSpec(name: "Chapter 4 — Night Ferry", number: 4, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 20, historyHoursAgo: nil),
                ChapterSpec(name: "Extra — Sketchbook Notes", number: -1, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 12, historyHoursAgo: nil)
            ]
        ),
        MangaSpec(
            slug: "orbit-bakery",
            url: "/fixture/orbit-bakery",
            title: "Orbit Bakery",
            altTitles: ["Kido Pan"],
            author: "Ren Sato",
            artist: "Mio Fujimoto",
            synopsis: "On a bustling low-orbit ring station, two apprentice bakers try to keep sourdough starters alive in microgravity.",
            genres: ["Sci-Fi", "Comedy", "Cooking"],
            status: .ongoing,
            readingMode: .rightToLeft,
            categoryName: "Reading",
            primaryRGB: (0.11, 0.39, 0.36),
            accentRGB: (0.96, 0.80, 0.42),
            chapters: [
                ChapterSpec(name: "Chapter 1 — Zero-G Fermentation", number: 1, scanlator: "Shiori Demo", isRead: true, isBookmarked: false, lastPageRead: 19, totalPages: 19, historyHoursAgo: 52),
                ChapterSpec(name: "Chapter 2 — Dock 7 Brioche", number: 2, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 4, totalPages: 21, historyHoursAgo: 6),
                ChapterSpec(name: "Chapter 3 — Solar Flare Bagels", number: 3, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 20, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 4 — Night Shift Pretzels", number: 4, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 22, historyHoursAgo: nil)
            ]
        ),
        MangaSpec(
            slug: "cobalt-tower",
            url: "/fixture/cobalt-tower",
            title: "Cobalt Tower",
            altTitles: ["Blue Spire"],
            author: "Jisoo Park",
            artist: "Jisoo Park",
            synopsis: "A vertical full-color adventure following a cartographer mapping an ever-shifting crystalline spire above the clouds.",
            genres: ["Action", "Adventure", "Webtoon"],
            status: .ongoing,
            readingMode: .webtoon,
            categoryName: "Plan to Read",
            primaryRGB: (0.18, 0.16, 0.45),
            accentRGB: (0.28, 0.72, 0.92),
            chapters: [
                ChapterSpec(name: "Ep. 1 — First Ascent", number: 1, scanlator: "Vertical Press", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 34, historyHoursAgo: nil),
                ChapterSpec(name: "Ep. 2 — Glass Ridge", number: 2, scanlator: "Vertical Press", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 38, historyHoursAgo: nil),
                ChapterSpec(name: "Ep. 2.5 — Field Log", number: 2.5, scanlator: "Vertical Press", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 14, historyHoursAgo: nil),
                ChapterSpec(name: "Ep. 3 — Windward Gate", number: 3, scanlator: "Vertical Press", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 40, historyHoursAgo: nil)
            ]
        ),
        MangaSpec(
            slug: "cafeteria-of-echoes",
            url: "/fixture/cafeteria-of-echoes",
            title: "Café of Echoes",
            altTitles: ["Echo Café"],
            author: "Clara Moreau",
            artist: "Clara Moreau",
            synopsis: "A quiet corner café serves seasonal pour-overs to travelers passing between rain-soaked mountain valleys.",
            genres: ["Drama", "Slice of Life"],
            status: .completed,
            readingMode: .leftToRight,
            categoryName: "Completed",
            primaryRGB: (0.42, 0.24, 0.20),
            accentRGB: (0.87, 0.67, 0.54),
            chapters: [
                ChapterSpec(name: "Chapter 1 — Morning Drip", number: 1, scanlator: "Shiori Demo", isRead: true, isBookmarked: false, lastPageRead: 20, totalPages: 20, historyHoursAgo: 120),
                ChapterSpec(name: "Chapter 2 — Cedar Rain", number: 2, scanlator: "Shiori Demo", isRead: true, isBookmarked: true, lastPageRead: 18, totalPages: 18, historyHoursAgo: 110),
                ChapterSpec(name: "Chapter 3 — Last Train Home", number: 3, scanlator: "Shiori Demo", isRead: true, isBookmarked: false, lastPageRead: 28, totalPages: 28, historyHoursAgo: 96)
            ]
        ),
        MangaSpec(
            slug: "winter-botanist",
            url: "/fixture/winter-botanist",
            title: "Winter Botanist",
            altTitles: ["Fuyu no Shokubutsu"],
            author: "Kenji Mori",
            artist: "Yui Tanaka",
            synopsis: "Cataloging rare frost-blooming flora across northern islands before a sudden winter storm reshapes the coast.",
            genres: ["Historical", "Drama", "Nature"],
            status: .onHiatus,
            readingMode: .rightToLeft,
            categoryName: "Plan to Read",
            primaryRGB: (0.20, 0.30, 0.38),
            accentRGB: (0.72, 0.85, 0.90),
            chapters: [
                ChapterSpec(name: "Chapter 1 — Pressed Specimens", number: 1, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 24, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 2 — Snow Line", number: 2, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 22, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 3 — Greenhouse Glass", number: 3, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 26, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 4 — Driftwood Map", number: 4, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 20, historyHoursAgo: nil)
            ]
        ),
        MangaSpec(
            slug: "clockwork-signal",
            url: "/fixture/clockwork-signal",
            title: "Clockwork Signal",
            altTitles: ["Shōnen Signal"],
            author: "Aoi Watanabe",
            artist: "Aoi Watanabe",
            synopsis: "Radio club students pick up a repeating Morse broadcast originating from an abandoned mountain observatory.",
            genres: ["Mystery", "Shōnen", "Sci-Fi"],
            status: .ongoing,
            readingMode: .rightToLeft,
            categoryName: "Reading",
            primaryRGB: (0.36, 0.14, 0.24),
            accentRGB: (0.94, 0.44, 0.48),
            chapters: [
                ChapterSpec(name: "Chapter 1 — Static at Midnight", number: 1, scanlator: "Shiori Demo", isRead: true, isBookmarked: false, lastPageRead: 25, totalPages: 25, historyHoursAgo: 10),
                ChapterSpec(name: "Chapter 2 — Antenna Ridge", number: 2, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 23, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 3 — Brass Gears", number: 3, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 24, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 4 — Shortwave Echo", number: 4, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 22, historyHoursAgo: nil),
                ChapterSpec(name: "Chapter 5 — Signal Clear", number: 5, scanlator: "Shiori Demo", isRead: false, isBookmarked: false, lastPageRead: 0, totalPages: 27, historyHoursAgo: nil)
            ]
        )
    ]
}
