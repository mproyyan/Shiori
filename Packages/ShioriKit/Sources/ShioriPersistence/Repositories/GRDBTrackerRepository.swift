import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `TrackerRepository`.
public struct GRDBTrackerRepository: TrackerRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    // MARK: - Accounts

    public func observeAccounts() -> AsyncThrowingStream<[TrackerAccount], Error> {
        let observation = ValueObservation.tracking { db -> [TrackerAccount] in
            try TrackerAccountRecord
                .order(Column("service_id").asc)
                .fetchAll(db)
                .compactMap { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchAccounts() async throws -> [TrackerAccount] {
        try await writer.read { db in
            try TrackerAccountRecord
                .order(Column("service_id").asc)
                .fetchAll(db)
                .compactMap { $0.toDomain() }
        }
    }

    public func fetchAccount(serviceID: TrackerServiceID) async throws -> TrackerAccount? {
        try await writer.read { db in
            try TrackerAccountRecord.fetchOne(db, key: serviceID.rawValue)?.toDomain()
        }
    }

    public func upsertAccount(_ account: TrackerAccount) async throws {
        try await writer.write { db in
            try TrackerAccountRecord(domain: account).save(db)
        }
    }

    public func deleteAccount(serviceID: TrackerServiceID) async throws {
        try await writer.write { db in
            _ = try TrackerAccountRecord.deleteOne(db, key: serviceID.rawValue)
        }
    }

    // MARK: - Bindings

    public func observeBindings(mangaID: Int64) -> AsyncThrowingStream<[TrackerBinding], Error> {
        let observation = ValueObservation.tracking { db -> [TrackerBinding] in
            try TrackerBindingRecord
                .filter(Column("manga_id") == mangaID)
                .order(Column("service_id").asc)
                .fetchAll(db)
                .compactMap { $0.toDomain() }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchBindings(mangaID: Int64) async throws -> [TrackerBinding] {
        try await writer.read { db in
            try TrackerBindingRecord
                .filter(Column("manga_id") == mangaID)
                .order(Column("service_id").asc)
                .fetchAll(db)
                .compactMap { $0.toDomain() }
        }
    }

    public func fetchAllBindings() async throws -> [TrackerBinding] {
        try await writer.read { db in
            try TrackerBindingRecord
                .order(Column("manga_id").asc, Column("service_id").asc)
                .fetchAll(db)
                .compactMap { $0.toDomain() }
        }
    }

    public func fetchBinding(id: Int64) async throws -> TrackerBinding? {
        try await writer.read { db in
            try TrackerBindingRecord.fetchOne(db, key: id)?.toDomain()
        }
    }

    public func upsertBinding(_ binding: TrackerBinding) async throws -> TrackerBinding {
        try await writer.write { db in
            var record = TrackerBindingRecord(domain: binding)
            if record.id == nil,
               let existing = try TrackerBindingRecord
                .filter(Column("manga_id") == record.mangaID && Column("service_id") == record.serviceID)
                .fetchOne(db) {
                record.id = existing.id
            }
            try record.save(db)
            guard let domain = record.toDomain() else {
                throw DatabaseError(message: "Invalid tracker service_id '\(record.serviceID)'.")
            }
            return domain
        }
    }

    public func deleteBinding(id: Int64) async throws {
        try await writer.write { db in
            _ = try TrackerBindingRecord.deleteOne(db, key: id)
        }
    }

    // MARK: - Pending Sync Queue

    public func enqueuePendingSync(_ sync: PendingTrackerSync) async throws -> PendingTrackerSync {
        try await writer.write { db in
            var record = PendingTrackerSyncRecord(domain: sync)
            try record.insert(db)
            return record.toDomain()
        }
    }

    public func fetchDuePendingSyncs(now: Date) async throws -> [PendingTrackerSync] {
        try await writer.read { db in
            try PendingTrackerSyncRecord
                .filter(Column("next_attempt_at") <= now.timeIntervalSince1970)
                .order(Column("next_attempt_at").asc, Column("id").asc)
                .fetchAll(db)
                .map { $0.toDomain() }
        }
    }

    public func fetchPendingSyncCount() async throws -> Int {
        try await writer.read { db in
            try PendingTrackerSyncRecord.fetchCount(db)
        }
    }

    public func markPendingSyncFailed(id: Int64, retryCount: Int, nextAttemptAt: Date) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE pending_tracker_sync SET retry_count = ?, next_attempt_at = ? WHERE id = ?",
                arguments: [retryCount, nextAttemptAt.timeIntervalSince1970, id]
            )
        }
    }

    public func deletePendingSync(id: Int64) async throws {
        try await writer.write { db in
            _ = try PendingTrackerSyncRecord.deleteOne(db, key: id)
        }
    }

    // MARK: - Duplicate Ignores

    public func fetchIgnoredDuplicatePairs() async throws -> Set<String> {
        try await writer.read { db in
            let rows = try DuplicateIgnoreRecord.fetchAll(db)
            return Set(rows.map { "\($0.mangaIDA):\($0.mangaIDB)" })
        }
    }

    public func ignoreDuplicatePair(mangaIDA: Int64, mangaIDB: Int64) async throws {
        guard mangaIDA != mangaIDB else { return }
        try await writer.write { db in
            let record = DuplicateIgnoreRecord(mangaIDA: mangaIDA, mangaIDB: mangaIDB)
            try record.save(db)
        }
    }

    // MARK: - Recent Updates

    public func observeRecentUpdates(limit: Int = 200) -> AsyncThrowingStream<[UpdateEntry], Error> {
        let observation = ValueObservation.tracking { db -> [UpdateEntry] in
            try Self.queryRecentUpdates(in: db, limit: limit)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchRecentUpdates(limit: Int = 200) async throws -> [UpdateEntry] {
        try await writer.read { db in
            try Self.queryRecentUpdates(in: db, limit: limit)
        }
    }

    private static func queryRecentUpdates(in db: Database, limit: Int) throws -> [UpdateEntry] {
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT c.id AS chapter_id,
                       c.manga_id AS manga_id,
                       c.name AS chapter_name,
                       c.chapter_number AS chapter_number,
                       c.date_fetched AS date_fetched,
                       c.date_uploaded AS date_uploaded,
                       c.is_read AS is_read,
                       c.is_downloaded AS is_downloaded,
                       m.title AS manga_title,
                       m.thumbnail_url AS manga_thumbnail_url,
                       m.source_id AS source_id
                FROM chapter c
                JOIN manga m ON m.id = c.manga_id
                WHERE m.is_favorite = 1
                ORDER BY c.date_fetched DESC, c.id DESC
                LIMIT ?
                """,
            arguments: [max(1, limit)]
        )

        return rows.map { row in
            UpdateEntry(
                mangaID: row["manga_id"],
                mangaTitle: row["manga_title"],
                mangaThumbnailURL: row["manga_thumbnail_url"],
                sourceID: row["source_id"],
                chapterID: row["chapter_id"],
                chapterName: row["chapter_name"],
                chapterNumber: row["chapter_number"],
                dateFetched: Date(timeIntervalSince1970: row["date_fetched"]),
                dateUploaded: (row["date_uploaded"] as Double?).map(Date.init(timeIntervalSince1970:)),
                isRead: row["is_read"],
                isDownloaded: row["is_downloaded"]
            )
        }
    }

    // MARK: - Duplicate Merge

    public func mergeDuplicateManga(primaryID: Int64, secondaryID: Int64) async throws {
        guard primaryID != secondaryID else { return }
        try await writer.write { db in
            // 1. Copy missing category links onto primary.
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO manga_category (manga_id, category_id)
                    SELECT ?, category_id FROM manga_category WHERE manga_id = ?
                    """,
                arguments: [primaryID, secondaryID]
            )

            // 2. Promote read/bookmark/progress flags onto matching chapters in primary.
            let primaryChapters = try ChapterRecord.filter(Column("manga_id") == primaryID).fetchAll(db)
            let secondaryChapters = try ChapterRecord.filter(Column("manga_id") == secondaryID).fetchAll(db)

            var secondaryByNumber: [Double: ChapterRecord] = [:]
            var secondaryByName: [String: ChapterRecord] = [:]
            for sec in secondaryChapters {
                if sec.chapterNumber >= 0 {
                    secondaryByNumber[sec.chapterNumber] = sec
                }
                secondaryByName[sec.name.lowercased()] = sec
            }

            for var prim in primaryChapters {
                let match = (prim.chapterNumber >= 0 ? secondaryByNumber[prim.chapterNumber] : nil)
                    ?? secondaryByName[prim.name.lowercased()]
                guard let match else { continue }

                let nextRead = prim.isRead || match.isRead
                let nextBookmarked = prim.isBookmarked || match.isBookmarked
                let nextLastPage = max(prim.lastPageRead, match.lastPageRead)
                if nextRead != prim.isRead || nextBookmarked != prim.isBookmarked || nextLastPage != prim.lastPageRead {
                    prim.isRead = nextRead
                    prim.isBookmarked = nextBookmarked
                    prim.lastPageRead = nextLastPage
                    try prim.update(db)
                }
            }

            // 3. Copy missing tracker bindings onto primary.
            let primaryServices = Set(
                try String.fetchAll(
                    db,
                    sql: "SELECT service_id FROM tracker_binding WHERE manga_id = ?",
                    arguments: [primaryID]
                )
            )
            let secondaryBindings = try TrackerBindingRecord.filter(Column("manga_id") == secondaryID).fetchAll(db)
            for var binding in secondaryBindings where !primaryServices.contains(binding.serviceID) {
                binding.id = nil
                binding.mangaID = primaryID
                try binding.insert(db)
            }

            // 4. Unfavorite secondary without destroying history/chapters.
            try db.execute(
                sql: "UPDATE manga SET is_favorite = 0 WHERE id = ?",
                arguments: [secondaryID]
            )
        }
    }
}
