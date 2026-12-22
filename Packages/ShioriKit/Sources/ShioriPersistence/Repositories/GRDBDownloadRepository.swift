import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `DownloadRepository`.
public struct GRDBDownloadRepository: DownloadRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeQueue() -> AsyncThrowingStream<[DownloadQueueItem], Error> {
        let observation = ValueObservation.tracking { db -> [DownloadQueueItem] in
            try Self.fetchQueueItems(in: db, mangaID: nil)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func observeActiveCount() -> AsyncThrowingStream<Int, Error> {
        let observation = ValueObservation.tracking { db -> Int in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM download_queue WHERE state IN (0, 1, 2)"
            ) ?? 0
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func observeQueueForManga(mangaID: Int64) -> AsyncThrowingStream<[DownloadQueueItem], Error> {
        let observation = ValueObservation.tracking { db -> [DownloadQueueItem] in
            try Self.fetchQueueItems(in: db, mangaID: mangaID)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchQueue() async throws -> [DownloadQueueItem] {
        try await writer.read { db in
            try Self.fetchQueueItems(in: db, mangaID: nil)
        }
    }

    public func fetchItem(chapterID: Int64) async throws -> DownloadQueueItem? {
        try await writer.read { db in
            let sql = """
                SELECT q.*, m.title AS manga_title, c.name AS chapter_name, c.chapter_number AS chapter_number
                FROM download_queue q
                JOIN manga m ON m.id = q.manga_id
                JOIN chapter c ON c.id = q.chapter_id
                WHERE q.chapter_id = ?
                LIMIT 1
                """
            guard let row = try Row.fetchOne(db, sql: sql, arguments: [chapterID]) else {
                return nil
            }
            return try Self.decodeJoinedRow(row)
        }
    }

    public func enqueue(chapterIDs: [Int64]) async throws -> [DownloadQueueItem] {
        guard !chapterIDs.isEmpty else { return [] }
        return try await writer.write { db in
            let now = Date.now.timeIntervalSince1970
            var nextPriority = (try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(priority), -1) + 1 FROM download_queue")) ?? 0
            var affected: [Int64] = []

            for chapterID in chapterIDs {
                guard let chapter = try ChapterRecord.fetchOne(db, key: chapterID),
                      !chapter.isDownloaded,
                      let manga = try MangaRecord.fetchOne(db, key: chapter.mangaID) else {
                    continue
                }

                if var existing = try DownloadQueueRecord
                    .filter(Column("chapter_id") == chapterID)
                    .fetchOne(db) {
                    if existing.state == DownloadState.failed.rawValue || existing.state == DownloadState.paused.rawValue {
                        existing.state = DownloadState.queued.rawValue
                        existing.lastErrorCode = nil
                        existing.lastErrorMessage = nil
                        existing.retryCount = 0
                        existing.updatedAt = now
                        try existing.update(db)
                    }
                    affected.append(chapterID)
                    continue
                }

                var record = DownloadQueueRecord(
                    id: nil,
                    chapterID: chapterID,
                    mangaID: chapter.mangaID,
                    sourceID: manga.sourceID,
                    state: DownloadState.queued.rawValue,
                    priority: nextPriority,
                    downloadedPages: 0,
                    totalPages: 0,
                    bytesDownloaded: 0,
                    retryCount: 0,
                    lastErrorCode: nil,
                    lastErrorMessage: nil,
                    enqueuedAt: now,
                    updatedAt: now
                )
                nextPriority += 1
                try record.insert(db)
                affected.append(chapterID)
            }

            let all = try Self.fetchQueueItems(in: db, mangaID: nil)
            let affectedSet = Set(affected)
            return all.filter { affectedSet.contains($0.chapterID) }
        }
    }

    public func updateState(
        chapterID: Int64,
        state: DownloadState,
        downloadedPages: Int?,
        totalPages: Int?,
        bytesDownloaded: Int64?,
        retryCount: Int?,
        errorCode: String?,
        errorMessage: String?
    ) async throws {
        try await writer.write { db in
            guard var record = try DownloadQueueRecord
                .filter(Column("chapter_id") == chapterID)
                .fetchOne(db) else {
                return
            }
            record.state = state.rawValue
            if let downloadedPages { record.downloadedPages = downloadedPages }
            if let totalPages { record.totalPages = totalPages }
            if let bytesDownloaded { record.bytesDownloaded = bytesDownloaded }
            if let retryCount { record.retryCount = retryCount }
            record.lastErrorCode = errorCode
            record.lastErrorMessage = errorMessage
            record.updatedAt = Date.now.timeIntervalSince1970
            try record.update(db)
        }
    }

    public func markChapterCompleted(chapterID: Int64, totalPages: Int, bytesDownloaded: Int64) async throws {
        try await writer.write { db in
            let now = Date.now.timeIntervalSince1970
            try db.execute(
                sql: """
                    UPDATE download_queue
                    SET state = ?, downloaded_pages = ?, total_pages = ?, bytes_downloaded = ?,
                        last_error_code = NULL, last_error_message = NULL, updated_at = ?
                    WHERE chapter_id = ?
                    """,
                arguments: [DownloadState.completed.rawValue, totalPages, totalPages, bytesDownloaded, now, chapterID]
            )
            try db.execute(
                sql: """
                    UPDATE chapter
                    SET is_downloaded = 1, download_bytes = ?, total_pages = COALESCE(total_pages, ?)
                    WHERE id = ?
                    """,
                arguments: [bytesDownloaded, totalPages, chapterID]
            )
        }
    }

    public func markChaptersDeleted(chapterIDs: [Int64]) async throws {
        guard !chapterIDs.isEmpty else { return }
        try await writer.write { db in
            let placeholders = Array(repeating: "?", count: chapterIDs.count).joined(separator: ",")
            let args = StatementArguments(chapterIDs)
            try db.execute(
                sql: "UPDATE chapter SET is_downloaded = 0, download_bytes = 0 WHERE id IN (\(placeholders))",
                arguments: args
            )
            try db.execute(
                sql: "DELETE FROM download_queue WHERE chapter_id IN (\(placeholders))",
                arguments: args
            )
        }
    }

    public func removeFromQueue(chapterIDs: [Int64]) async throws {
        guard !chapterIDs.isEmpty else { return }
        try await writer.write { db in
            let placeholders = Array(repeating: "?", count: chapterIDs.count).joined(separator: ",")
            try db.execute(
                sql: "DELETE FROM download_queue WHERE chapter_id IN (\(placeholders))",
                arguments: StatementArguments(chapterIDs)
            )
        }
    }

    public func clearCompleted() async throws {
        try await writer.write { db in
            try db.execute(
                sql: "DELETE FROM download_queue WHERE state = ?",
                arguments: [DownloadState.completed.rawValue]
            )
        }
    }

    public func reorderQueue(orderedChapterIDs: [Int64]) async throws {
        guard !orderedChapterIDs.isEmpty else { return }
        try await writer.write { db in
            let now = Date.now.timeIntervalSince1970
            for (index, chapterID) in orderedChapterIDs.enumerated() {
                try db.execute(
                    sql: "UPDATE download_queue SET priority = ?, updated_at = ? WHERE chapter_id = ?",
                    arguments: [index, now, chapterID]
                )
            }
        }
    }

    public func moveToTop(chapterID: Int64) async throws {
        try await writer.write { db in
            let records = try DownloadQueueRecord.fetchAll(
                db,
                sql: "SELECT * FROM download_queue ORDER BY priority ASC, enqueued_at ASC"
            )
            var ids = records.map(\.chapterID)
            guard let idx = ids.firstIndex(of: chapterID) else { return }
            ids.remove(at: idx)
            ids.insert(chapterID, at: 0)
            let now = Date.now.timeIntervalSince1970
            for (priority, id) in ids.enumerated() {
                try db.execute(
                    sql: "UPDATE download_queue SET priority = ?, updated_at = ? WHERE chapter_id = ?",
                    arguments: [priority, now, id]
                )
            }
        }
    }

    public func moveToBottom(chapterID: Int64) async throws {
        try await writer.write { db in
            let records = try DownloadQueueRecord.fetchAll(
                db,
                sql: "SELECT * FROM download_queue ORDER BY priority ASC, enqueued_at ASC"
            )
            var ids = records.map(\.chapterID)
            guard let idx = ids.firstIndex(of: chapterID) else { return }
            ids.remove(at: idx)
            ids.append(chapterID)
            let now = Date.now.timeIntervalSince1970
            for (priority, id) in ids.enumerated() {
                try db.execute(
                    sql: "UPDATE download_queue SET priority = ?, updated_at = ? WHERE chapter_id = ?",
                    arguments: [priority, now, id]
                )
            }
        }
    }

    public func transitionStates(from states: [DownloadState], to target: DownloadState) async throws -> Int {
        guard !states.isEmpty else { return 0 }
        return try await writer.write { db in
            let placeholders = Array(repeating: "?", count: states.count).joined(separator: ",")
            var args: [DatabaseValueConvertible?] = [target.rawValue, Date.now.timeIntervalSince1970]
            args.append(contentsOf: states.map(\.rawValue))
            try db.execute(
                sql: "UPDATE download_queue SET state = ?, updated_at = ? WHERE state IN (\(placeholders))",
                arguments: StatementArguments(args)
            )
            return db.changesCount
        }
    }

    public func fetchStorageBreakdown() async throws -> [MangaStorageSummary] {
        try await writer.read { db in
            let sql = """
                SELECT m.id, m.source_id, m.title, m.thumbnail_url,
                       COUNT(c.id) AS downloaded_count,
                       SUM(CASE WHEN c.is_read = 1 THEN 1 ELSE 0 END) AS read_count,
                       COALESCE(SUM(c.download_bytes), 0) AS total_bytes
                FROM manga m
                JOIN chapter c ON c.manga_id = m.id
                WHERE c.is_downloaded = 1
                GROUP BY m.id
                ORDER BY total_bytes DESC, m.title ASC
                """
            return try Row.fetchAll(db, sql: sql).map { row in
                MangaStorageSummary(
                    id: row["id"],
                    sourceID: row["source_id"],
                    title: row["title"],
                    thumbnailURL: row["thumbnail_url"],
                    downloadedChapterCount: row["downloaded_count"],
                    readDownloadedChapterCount: row["read_count"],
                    totalBytes: row["total_bytes"]
                )
            }
        }
    }

    public func fetchDownloadedChapters(mangaID: Int64?) async throws -> [(manga: Manga, chapter: Chapter)] {
        try await writer.read { db in
            let chapterRecords: [ChapterRecord]
            if let mangaID {
                chapterRecords = try ChapterRecord
                    .filter(Column("is_downloaded") == true && Column("manga_id") == mangaID)
                    .fetchAll(db)
            } else {
                chapterRecords = try ChapterRecord
                    .filter(Column("is_downloaded") == true)
                    .fetchAll(db)
            }
            return try Self.pairWithManga(chapterRecords, in: db)
        }
    }

    public func fetchReadDownloadedChapters() async throws -> [(manga: Manga, chapter: Chapter)] {
        try await writer.read { db in
            let chapterRecords = try ChapterRecord
                .filter(Column("is_downloaded") == true && Column("is_read") == true)
                .fetchAll(db)
            return try Self.pairWithManga(chapterRecords, in: db)
        }
    }

    public func fetchChapterContext(chapterID: Int64) async throws -> (manga: Manga, chapter: Chapter)? {
        try await writer.read { db in
            guard let chapterRecord = try ChapterRecord.fetchOne(db, key: chapterID),
                  let mangaRecord = try MangaRecord.fetchOne(db, key: chapterRecord.mangaID) else {
                return nil
            }
            return (manga: mangaRecord.toDomain(), chapter: chapterRecord.toDomain())
        }
    }

    private static func pairWithManga(
        _ chapters: [ChapterRecord],
        in db: Database
    ) throws -> [(manga: Manga, chapter: Chapter)] {
        guard !chapters.isEmpty else { return [] }
        let mangaIDs = Array(Set(chapters.map(\.mangaID)))
        let mangas = try MangaRecord.fetchAll(db, keys: mangaIDs)
        let mangaByID = Dictionary(uniqueKeysWithValues: mangas.compactMap { m -> (Int64, Manga)? in
            guard let id = m.id else { return nil }
            return (id, m.toDomain())
        })
        return chapters.compactMap { ch in
            guard let manga = mangaByID[ch.mangaID] else { return nil }
            return (manga: manga, chapter: ch.toDomain())
        }
    }

    private static func fetchQueueItems(in db: Database, mangaID: Int64?) throws -> [DownloadQueueItem] {
        var sql = """
            SELECT q.*, m.title AS manga_title, c.name AS chapter_name, c.chapter_number AS chapter_number
            FROM download_queue q
            JOIN manga m ON m.id = q.manga_id
            JOIN chapter c ON c.id = q.chapter_id
            """
        var args: [DatabaseValueConvertible?] = []
        if let mangaID {
            sql += " WHERE q.manga_id = ?"
            args.append(mangaID)
        }
        sql += " ORDER BY q.priority ASC, q.enqueued_at ASC"
        return try Row.fetchAll(db, sql: sql, arguments: StatementArguments(args)).map { row in
            try decodeJoinedRow(row)
        }
    }

    private static func decodeJoinedRow(_ row: Row) throws -> DownloadQueueItem {
        let record = try DownloadQueueRecord(row: row)
        return record.toDomain(
            mangaTitle: row["manga_title"],
            chapterName: row["chapter_name"],
            chapterNumber: row["chapter_number"]
        )
    }
}
