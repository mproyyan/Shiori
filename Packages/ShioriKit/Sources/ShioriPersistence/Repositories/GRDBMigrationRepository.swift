import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `MigrationRepository` performing atomic progress, category, history, and tracker transfers.
public struct GRDBMigrationRepository: MigrationRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeMigrationSources() -> AsyncThrowingStream<[MigrationSourceSummary], Error> {
        let observation = ValueObservation.tracking { db -> [MigrationSourceSummary] in
            try Self.queryMigrationSources(in: db)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchMigrationSources() async throws -> [MigrationSourceSummary] {
        try await writer.read { db in
            try Self.queryMigrationSources(in: db)
        }
    }

    public func observeFavoritedManga(forSourceID sourceID: String) -> AsyncThrowingStream<[LibraryMangaSummary], Error> {
        let observation = ValueObservation.tracking { db -> [LibraryMangaSummary] in
            try Self.queryFavoritedManga(in: db, sourceID: sourceID)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchFavoritedManga(forSourceID sourceID: String) async throws -> [LibraryMangaSummary] {
        try await writer.read { db in
            try Self.queryFavoritedManga(in: db, sourceID: sourceID)
        }
    }

    public func executeMigration(
        sourceMangaID: Int64,
        targetMangaID: Int64,
        options: MigrationOptions
    ) async throws -> MigrationResult {
        guard sourceMangaID != targetMangaID else {
            throw DatabaseError(message: "Cannot migrate a manga to itself.")
        }

        return try await writer.write { db in
            guard let sourceManga = try MangaRecord.fetchOne(db, key: sourceMangaID),
                  var targetManga = try MangaRecord.fetchOne(db, key: targetMangaID) else {
                throw DatabaseError(message: "Source or target manga could not be found.")
            }

            // 1. Mark target as favorite and optionally copy settings & earliest date_added.
            targetManga.isFavorite = true
            if options.transferSettings {
                if let srcDate = sourceManga.dateAdded {
                    targetManga.dateAdded = targetManga.dateAdded.map { min($0, srcDate) } ?? srcDate
                } else if targetManga.dateAdded == nil {
                    targetManga.dateAdded = Date.now.timeIntervalSince1970
                }
                if targetManga.readingModeOverride == nil {
                    targetManga.readingModeOverride = sourceManga.readingModeOverride
                }
                targetManga.updateStrategy = sourceManga.updateStrategy
                targetManga.viewerFlags = sourceManga.viewerFlags
            } else if targetManga.dateAdded == nil {
                targetManga.dateAdded = Date.now.timeIntervalSince1970
            }
            try targetManga.update(db)

            // 2. Transfer missing category links.
            var transferredCategories = 0
            if options.transferCategories {
                let existingTargetCategories = Set(
                    try Int64.fetchAll(
                        db,
                        sql: "SELECT category_id FROM manga_category WHERE manga_id = ?",
                        arguments: [targetMangaID]
                    )
                )
                let sourceCategories = try Int64.fetchAll(
                    db,
                    sql: "SELECT category_id FROM manga_category WHERE manga_id = ?",
                    arguments: [sourceMangaID]
                )
                for catID in sourceCategories where !existingTargetCategories.contains(catID) {
                    try db.execute(
                        sql: "INSERT OR IGNORE INTO manga_category (manga_id, category_id) VALUES (?, ?)",
                        arguments: [targetMangaID, catID]
                    )
                    transferredCategories += 1
                }
            }

            // 3. Match chapters and transfer read/bookmark/lastPageRead + reading_history.
            var matchedChapters = 0
            if options.transferChapters {
                let sourceChapters = try ChapterRecord
                    .filter(Column("manga_id") == sourceMangaID)
                    .fetchAll(db)
                let targetChapters = try ChapterRecord
                    .filter(Column("manga_id") == targetMangaID)
                    .fetchAll(db)

                let sourceHistoryRows = try Row.fetchAll(
                    db,
                    sql: "SELECT chapter_id, last_read_at, session_duration_seconds FROM reading_history WHERE manga_id = ?",
                    arguments: [sourceMangaID]
                )
                var historyBySourceChapterID: [Int64: (lastReadAt: Double, duration: Int64)] = [:]
                for row in sourceHistoryRows {
                    let chID: Int64 = row["chapter_id"]
                    let lastRead: Double = row["last_read_at"]
                    let duration: Int64 = row["session_duration_seconds"]
                    historyBySourceChapterID[chID] = (lastRead, duration)
                }

                // Use rounded-milli chapter key so Float32 `.tachibk` values match Double chapter numbers reliably.
                var sourceByNumber: [Int: ChapterRecord] = [:]
                var sourceByName: [String: ChapterRecord] = [:]
                for src in sourceChapters {
                    if src.chapterNumber >= 0 {
                        let key = Int((src.chapterNumber * 1000.0).rounded())
                        if let existing = sourceByNumber[key] {
                            if (src.isRead && !existing.isRead) || src.lastPageRead > existing.lastPageRead {
                                sourceByNumber[key] = src
                            }
                        } else {
                            sourceByNumber[key] = src
                        }
                    }
                    let nameKey = src.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !nameKey.isEmpty {
                        if let existing = sourceByName[nameKey] {
                            if (src.isRead && !existing.isRead) || src.lastPageRead > existing.lastPageRead {
                                sourceByName[nameKey] = src
                            }
                        } else {
                            sourceByName[nameKey] = src
                        }
                    }
                }

                for var tgt in targetChapters {
                    let match: ChapterRecord? = {
                        if tgt.chapterNumber >= 0 {
                            let key = Int((tgt.chapterNumber * 1000.0).rounded())
                            if let byNum = sourceByNumber[key] { return byNum }
                        }
                        let nameKey = tgt.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        return sourceByName[nameKey]
                    }()

                    guard let src = match else { continue }
                    matchedChapters += 1

                    let nextRead = tgt.isRead || src.isRead
                    let nextBookmarked = tgt.isBookmarked || src.isBookmarked
                    let nextLastPage = max(tgt.lastPageRead, src.lastPageRead)
                    if nextRead != tgt.isRead || nextBookmarked != tgt.isBookmarked || nextLastPage != tgt.lastPageRead {
                        tgt.isRead = nextRead
                        tgt.isBookmarked = nextBookmarked
                        tgt.lastPageRead = nextLastPage
                        try tgt.update(db)
                    }

                    if let srcID = src.id,
                       let tgtID = tgt.id,
                       let hist = historyBySourceChapterID[srcID] {
                        try db.execute(
                            sql: """
                                INSERT INTO reading_history (manga_id, chapter_id, last_read_at, session_duration_seconds)
                                VALUES (?, ?, ?, ?)
                                ON CONFLICT(chapter_id) DO UPDATE SET
                                    manga_id = excluded.manga_id,
                                    last_read_at = MAX(reading_history.last_read_at, excluded.last_read_at),
                                    session_duration_seconds = MAX(reading_history.session_duration_seconds, excluded.session_duration_seconds)
                                """,
                            arguments: [targetMangaID, tgtID, hist.lastReadAt, hist.duration]
                        )
                    }
                }
            }

            // 4. Transfer tracker bindings without violating UNIQUE(manga_id, service_id).
            var transferredTrackers = 0
            if options.transferTrackers {
                let targetServices = Set(
                    try String.fetchAll(
                        db,
                        sql: "SELECT service_id FROM tracker_binding WHERE manga_id = ?",
                        arguments: [targetMangaID]
                    )
                )
                let sourceBindings = try TrackerBindingRecord
                    .filter(Column("manga_id") == sourceMangaID)
                    .fetchAll(db)

                for var binding in sourceBindings where !targetServices.contains(binding.serviceID) {
                    if options.mode == .migrate, let bindingID = binding.id {
                        // Preserve binding.id so pending_tracker_sync foreign keys stay attached.
                        try db.execute(
                            sql: "UPDATE tracker_binding SET manga_id = ? WHERE id = ?",
                            arguments: [targetMangaID, bindingID]
                        )
                    } else {
                        binding.id = nil
                        binding.mangaID = targetMangaID
                        try binding.insert(db)
                    }
                    transferredTrackers += 1
                }
            }

            // 5. Unfavorite source entry on move (`.migrate`), keep both on `.copy`.
            if options.mode == .migrate {
                try db.execute(
                    sql: "UPDATE manga SET is_favorite = 0 WHERE id = ?",
                    arguments: [sourceMangaID]
                )
            }

            return MigrationResult(
                sourceMangaID: sourceMangaID,
                targetMangaID: targetMangaID,
                targetSourceID: targetManga.sourceID,
                targetTitle: targetManga.title,
                mode: options.mode,
                matchedChaptersCount: matchedChapters,
                transferredCategoriesCount: transferredCategories,
                transferredTrackersCount: transferredTrackers,
                deletedOldDownloads: false
            )
        }
    }

    private static func queryMigrationSources(in db: Database) throws -> [MigrationSourceSummary] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT m.source_id AS source_id,
                       COALESCE(s.name, m.source_id) AS source_name,
                       COALESCE(s.lang, 'all') AS lang,
                       COALESCE(s.is_enabled, 0) AS is_enabled,
                       COUNT(m.id) AS manga_count
                FROM manga m
                LEFT JOIN manga_source s ON s.id = m.source_id
                WHERE m.is_favorite = 1
                GROUP BY m.source_id
                """
        )

        return rows.map { row in
            let sourceID: String = row["source_id"]
            let isEnabled: Bool = row["is_enabled"]
            let isUnmapped = sourceID.hasPrefix("mihon.") || !isEnabled
            return MigrationSourceSummary(
                id: sourceID,
                sourceName: row["source_name"],
                lang: row["lang"],
                isEnabled: isEnabled,
                isUnmapped: isUnmapped,
                mangaCount: row["manga_count"]
            )
        }
        .sorted { lhs, rhs in
            if lhs.isUnmapped != rhs.isUnmapped {
                return lhs.isUnmapped && !rhs.isUnmapped
            }
            if lhs.mangaCount != rhs.mangaCount {
                return lhs.mangaCount > rhs.mangaCount
            }
            return lhs.sourceName.localizedCaseInsensitiveCompare(rhs.sourceName) == .orderedAscending
        }
    }

    private static func queryFavoritedManga(
        in db: Database,
        sourceID: String
    ) throws -> [LibraryMangaSummary] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT m.id,
                       m.title,
                       m.thumbnail_url,
                       m.source_id,
                       m.status,
                       COUNT(c.id) AS total_chapters,
                       SUM(CASE WHEN c.id IS NOT NULL AND c.is_read = 0 THEN 1 ELSE 0 END) AS unread_count,
                       SUM(CASE WHEN c.id IS NOT NULL AND c.is_downloaded = 1 THEN 1 ELSE 0 END) AS downloaded_count
                FROM manga m
                LEFT JOIN chapter c ON c.manga_id = m.id
                WHERE m.is_favorite = 1 AND m.source_id = ?
                GROUP BY m.id
                ORDER BY m.title COLLATE NOCASE ASC
                """,
            arguments: [sourceID]
        )

        return rows.map { row in
            LibraryMangaSummary(
                id: row["id"],
                title: row["title"],
                thumbnailURL: row["thumbnail_url"],
                sourceID: row["source_id"],
                status: MangaStatus(rawValue: row["status"]) ?? .unknown,
                totalChapters: row["total_chapters"],
                unreadCount: row["unread_count"],
                downloadedCount: row["downloaded_count"]
            )
        }
    }
}
