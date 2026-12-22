import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `MangaRepository`.
public struct GRDBMangaRepository: MangaRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeLibrary(query: LibraryQuery) -> AsyncThrowingStream<[LibraryMangaSummary], Error> {
        let observation = ValueObservation.tracking { db -> [LibraryMangaSummary] in
            try Self.fetchLibrarySummaries(in: db, query: query)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func observeManga(id: Int64) -> AsyncThrowingStream<Manga?, Error> {
        let observation = ValueObservation.tracking { db -> Manga? in
            try MangaRecord.fetchOne(db, key: id)?.toDomain()
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchManga(id: Int64) async throws -> Manga? {
        try await writer.read { db in
            try MangaRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    public func upsertManga(_ manga: Manga) async throws -> Manga {
        try await writer.write { db in
            let altTitlesJSON = MangaRecord.encodeStringArray(manga.altTitles)
            let genresJSON = MangaRecord.encodeStringArray(manga.genres)
            let now = Date.now.timeIntervalSince1970

            try db.execute(
                sql: """
                    INSERT INTO manga (
                        source_id, url, title, alt_titles_json, author, artist, description,
                        genres_json, status, thumbnail_url, is_favorite, date_added,
                        last_updated, last_viewed_at, reading_mode_override, update_strategy, viewer_flags
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(source_id, url) DO UPDATE SET
                        title = excluded.title,
                        alt_titles_json = excluded.alt_titles_json,
                        author = COALESCE(excluded.author, manga.author),
                        artist = COALESCE(excluded.artist, manga.artist),
                        description = COALESCE(excluded.description, manga.description),
                        genres_json = CASE WHEN excluded.genres_json != '[]' THEN excluded.genres_json ELSE manga.genres_json END,
                        status = CASE WHEN excluded.status != 0 THEN excluded.status ELSE manga.status END,
                        thumbnail_url = COALESCE(excluded.thumbnail_url, manga.thumbnail_url),
                        last_updated = excluded.last_updated
                    """,
                arguments: [
                    manga.sourceID,
                    manga.url,
                    manga.title,
                    altTitlesJSON,
                    manga.author,
                    manga.artist,
                    manga.description,
                    genresJSON,
                    manga.status.rawValue,
                    manga.thumbnailURL,
                    manga.isFavorite,
                    manga.dateAdded?.timeIntervalSince1970,
                    manga.lastUpdated?.timeIntervalSince1970 ?? now,
                    manga.lastViewedAt?.timeIntervalSince1970,
                    manga.readingModeOverride?.rawValue,
                    manga.updateStrategy.rawValue,
                    manga.viewerFlags
                ]
            )

            guard let saved = try MangaRecord
                .filter(Column("source_id") == manga.sourceID && Column("url") == manga.url)
                .fetchOne(db)?
                .toDomain() else {
                throw DatabaseError(message: "Failed to reload upserted manga for \(manga.sourceID):\(manga.url)")
            }
            return saved
        }
    }

    public func setFavorite(mangaID: Int64, isFavorite: Bool, categoryIDs: [Int64]?) async throws {
        try await writer.write { db in
            let dateAdded: Double? = isFavorite ? Date.now.timeIntervalSince1970 : nil
            if isFavorite {
                try db.execute(
                    sql: "UPDATE manga SET is_favorite = 1, date_added = COALESCE(date_added, ?) WHERE id = ?",
                    arguments: [dateAdded, mangaID]
                )
            } else {
                // Retain chapters and reading history so re-favoriting restores progress,
                // while detaching the manga from all categories.
                try db.execute(
                    sql: "UPDATE manga SET is_favorite = 0 WHERE id = ?",
                    arguments: [mangaID]
                )
                try db.execute(
                    sql: "DELETE FROM manga_category WHERE manga_id = ?",
                    arguments: [mangaID]
                )
            }

            if let categoryIDs {
                try db.execute(sql: "DELETE FROM manga_category WHERE manga_id = ?", arguments: [mangaID])
                for categoryID in Set(categoryIDs) {
                    try MangaCategoryRecord(mangaID: mangaID, categoryID: categoryID).insert(db)
                }
            }
        }
    }

    public func updateReadingMode(mangaID: Int64, mode: ReadingMode?) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE manga SET reading_mode_override = ? WHERE id = ?",
                arguments: [mode?.rawValue, mangaID]
            )
        }
    }

    // MARK: - Projection Query Builder

    static func fetchLibrarySummaries(in db: Database, query: LibraryQuery) throws -> [LibraryMangaSummary] {
        var sqlParts: [String] = [
            """
            SELECT m.id,
                   m.title,
                   m.thumbnail_url,
                   m.source_id,
                   m.status,
                   m.date_added,
                   COUNT(c.id) AS total_chapters,
                   COALESCE(SUM(CASE WHEN c.is_read = 0 THEN 1 ELSE 0 END), 0) AS unread_count,
                   COALESCE(SUM(CASE WHEN c.is_downloaded = 1 THEN 1 ELSE 0 END), 0) AS downloaded_count,
                   (SELECT MAX(h.last_read_at) FROM reading_history h WHERE h.manga_id = m.id) AS last_read_at,
                   COALESCE(SUM(CASE WHEN c.is_bookmarked = 1 THEN 1 ELSE 0 END), 0) AS bookmark_count,
                   COALESCE(SUM(CASE WHEN c.is_read = 1 OR c.last_page_read > 0 THEN 1 ELSE 0 END), 0) AS started_count
            FROM manga m
            """
        ]
        var arguments: [DatabaseValueConvertible?] = []

        if let ftsQuery = FTSQuerySanitizer.sanitize(query.searchText) {
            sqlParts.append("JOIN manga_fts ON manga_fts.rowid = m.id")
            arguments.append(ftsQuery)
        }
        let hasFTS = arguments.count == 1
        var ftsArgument: String?
        if hasFTS {
            ftsArgument = arguments.removeFirst() as? String
        }

        if let categoryID = query.categoryID {
            sqlParts.append("JOIN manga_category mc ON mc.manga_id = m.id AND mc.category_id = ?")
            arguments.append(categoryID)
        }

        sqlParts.append("LEFT JOIN chapter c ON c.manga_id = m.id")

        var whereClauses: [String] = ["m.is_favorite = 1"]
        if let ftsArgument {
            whereClauses.append("manga_fts MATCH ?")
            arguments.append(ftsArgument)
        }
        if query.filters.contains(.completed) {
            whereClauses.append("m.status IN (?, ?)")
            arguments.append(MangaStatus.completed.rawValue)
            arguments.append(MangaStatus.publishingFinished.rawValue)
        }

        sqlParts.append("WHERE " + whereClauses.joined(separator: " AND "))
        sqlParts.append("GROUP BY m.id")

        var havingClauses: [String] = []
        if query.filters.contains(.unread) {
            havingClauses.append("unread_count > 0")
        }
        if query.filters.contains(.started) {
            havingClauses.append("started_count > 0")
        }
        if query.filters.contains(.hasBookmarks) {
            havingClauses.append("bookmark_count > 0")
        }
        if query.filters.contains(.downloadedOnly) {
            havingClauses.append("downloaded_count > 0")
        }
        if !havingClauses.isEmpty {
            sqlParts.append("HAVING " + havingClauses.joined(separator: " AND "))
        }

        let direction = query.sortDirection == .ascending ? "ASC" : "DESC"
        let orderColumn: String = switch query.sortOption {
        case .alphabetical: "m.title COLLATE NOCASE"
        case .lastRead: "COALESCE(last_read_at, 0)"
        case .dateAdded: "COALESCE(m.date_added, 0)"
        case .unreadCount: "unread_count"
        case .totalChapters: "total_chapters"
        }
        sqlParts.append("ORDER BY \(orderColumn) \(direction), m.title COLLATE NOCASE ASC")

        let sql = sqlParts.joined(separator: "\n")
        let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))

        return rows.map { row in
            LibraryMangaSummary(
                id: row["id"],
                title: row["title"],
                thumbnailURL: row["thumbnail_url"],
                sourceID: row["source_id"],
                status: MangaStatus(rawValue: row["status"]) ?? .unknown,
                dateAdded: (row["date_added"] as Double?).map(Date.init(timeIntervalSince1970:)),
                totalChapters: row["total_chapters"],
                unreadCount: row["unread_count"],
                downloadedCount: row["downloaded_count"],
                lastReadAt: (row["last_read_at"] as Double?).map(Date.init(timeIntervalSince1970:))
            )
        }
    }
}
