import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `ChapterRepository`.
public struct GRDBChapterRepository: ChapterRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeChapters(
        mangaID: Int64,
        filter: ChapterFilter,
        sort: ChapterSort
    ) -> AsyncThrowingStream<[Chapter], Error> {
        let observation = ValueObservation.tracking { db -> [Chapter] in
            try Self.fetchChapters(in: db, mangaID: mangaID, filter: filter, sort: sort)
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func fetchChapters(mangaID: Int64) async throws -> [Chapter] {
        try await writer.read { db in
            try Self.fetchChapters(
                in: db,
                mangaID: mangaID,
                filter: ChapterFilter(),
                sort: .chapterNumberAscending
            )
        }
    }

    public func mergeRemoteChapters(
        mangaID: Int64,
        chapters remoteChapters: [RemoteChapterDTO]
    ) async throws -> ChapterMergeResult {
        try await writer.write { db in
            let existingRecords = try ChapterRecord
                .filter(Column("manga_id") == mangaID)
                .fetchAll(db)
            var existingByURL = Dictionary(uniqueKeysWithValues: existingRecords.map { ($0.url, $0) })

            var inserted = 0
            var updated = 0
            let now = Date.now.timeIntervalSince1970
            let isoParser = ISO8601DateFormatter()

            for (order, remote) in remoteChapters.enumerated() {
                let uploaded = remote.dateUploaded.flatMap { isoParser.date(from: $0)?.timeIntervalSince1970 }

                if var existing = existingByURL.removeValue(forKey: remote.url) {
                    // Never overwrite user progress or download flags.
                    existing.name = remote.name
                    existing.chapterNumber = remote.chapterNumber
                    existing.scanlator = remote.scanlator
                    existing.dateUploaded = uploaded ?? existing.dateUploaded
                    existing.sourceOrder = order
                    try existing.update(db)
                    updated += 1
                } else {
                    var record = ChapterRecord(
                        domain: Chapter(
                            id: nil,
                            mangaID: mangaID,
                            url: remote.url,
                            name: remote.name,
                            chapterNumber: remote.chapterNumber,
                            scanlator: remote.scanlator,
                            dateUploaded: uploaded.map(Date.init(timeIntervalSince1970:)),
                            dateFetched: Date(timeIntervalSince1970: now),
                            sourceOrder: order,
                            isRead: false,
                            isBookmarked: false,
                            lastPageRead: 0,
                            totalPages: nil,
                            isDownloaded: false,
                            downloadBytes: 0
                        )
                    )
                    try record.insert(db)
                    inserted += 1
                }
            }

            return ChapterMergeResult(
                insertedCount: inserted,
                updatedCount: updated,
                retainedMissingCount: existingByURL.count
            )
        }
    }

    public func updateProgress(chapterID: Int64, lastPage: Int, totalPages: Int?, isRead: Bool) async throws {
        try await writer.write { db in
            if let totalPages {
                try db.execute(
                    sql: "UPDATE chapter SET last_page_read = ?, total_pages = ?, is_read = ? WHERE id = ?",
                    arguments: [max(0, lastPage), totalPages, isRead, chapterID]
                )
            } else {
                try db.execute(
                    sql: "UPDATE chapter SET last_page_read = ?, is_read = ? WHERE id = ?",
                    arguments: [max(0, lastPage), isRead, chapterID]
                )
            }
        }
    }

    public func setRead(chapterIDs: [Int64], isRead: Bool) async throws {
        guard !chapterIDs.isEmpty else { return }
        try await writer.write { db in
            let placeholders = Array(repeating: "?", count: chapterIDs.count).joined(separator: ",")
            var arguments: [DatabaseValueConvertible?] = [isRead]
            arguments.append(contentsOf: chapterIDs)
            try db.execute(
                sql: "UPDATE chapter SET is_read = ? WHERE id IN (\(placeholders))",
                arguments: StatementArguments(arguments)
            )
        }
    }

    public func setBookmarked(chapterIDs: [Int64], isBookmarked: Bool) async throws {
        guard !chapterIDs.isEmpty else { return }
        try await writer.write { db in
            let placeholders = Array(repeating: "?", count: chapterIDs.count).joined(separator: ",")
            var arguments: [DatabaseValueConvertible?] = [isBookmarked]
            arguments.append(contentsOf: chapterIDs)
            try db.execute(
                sql: "UPDATE chapter SET is_bookmarked = ? WHERE id IN (\(placeholders))",
                arguments: StatementArguments(arguments)
            )
        }
    }

    private static func fetchChapters(
        in db: Database,
        mangaID: Int64,
        filter: ChapterFilter,
        sort: ChapterSort
    ) throws -> [Chapter] {
        var whereClauses = ["manga_id = ?"]
        let arguments: [DatabaseValueConvertible?] = [mangaID]

        if filter.showRead && !filter.showUnread {
            whereClauses.append("is_read = 1")
        } else if !filter.showRead && filter.showUnread {
            whereClauses.append("is_read = 0")
        } else if !filter.showRead && !filter.showUnread {
            return []
        }

        if filter.bookmarkedOnly {
            whereClauses.append("is_bookmarked = 1")
        }
        if filter.downloadedOnly {
            whereClauses.append("is_downloaded = 1")
        }

        let orderClause: String = switch sort {
        case .sourceOrderAscending: "source_order ASC"
        case .sourceOrderDescending: "source_order DESC"
        case .chapterNumberAscending: "chapter_number ASC, source_order ASC"
        case .chapterNumberDescending: "chapter_number DESC, source_order DESC"
        case .uploadDateAscending: "COALESCE(date_uploaded, 0) ASC, chapter_number ASC"
        case .uploadDateDescending: "COALESCE(date_uploaded, 0) DESC, chapter_number DESC"
        }

        let sql = """
            SELECT * FROM chapter
            WHERE \(whereClauses.joined(separator: " AND "))
            ORDER BY \(orderClause)
            """
        return try ChapterRecord.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
            .map { $0.toDomain() }
    }
}
