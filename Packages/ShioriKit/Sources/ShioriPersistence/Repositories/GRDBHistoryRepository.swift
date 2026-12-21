import Foundation
import GRDB
import ShioriCore

/// GRDB-backed implementation of `HistoryRepository`.
public struct GRDBHistoryRepository: HistoryRepository, Sendable {
    private let writer: any DatabaseWriter

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func observeHistory(search: String?, limit: Int) -> AsyncThrowingStream<[HistoryEntry], Error> {
        let trimmed = search?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let observation = ValueObservation.tracking { db -> [HistoryEntry] in
            var sql = """
                SELECT h.id,
                       h.manga_id,
                       m.title AS manga_title,
                       m.thumbnail_url,
                       h.chapter_id,
                       c.name AS chapter_name,
                       c.chapter_number,
                       h.last_read_at
                FROM reading_history h
                JOIN manga m ON m.id = h.manga_id
                JOIN chapter c ON c.id = h.chapter_id
                """
            var arguments: [DatabaseValueConvertible?] = []
            if !trimmed.isEmpty {
                sql += "\nWHERE (m.title LIKE ? COLLATE NOCASE OR c.name LIKE ? COLLATE NOCASE)"
                let pattern = "%\(trimmed)%"
                arguments.append(pattern)
                arguments.append(pattern)
            }
            sql += "\nORDER BY h.last_read_at DESC LIMIT ?"
            arguments.append(max(1, limit))

            let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
            return rows.map { row in
                HistoryEntry(
                    id: row["id"],
                    mangaID: row["manga_id"],
                    mangaTitle: row["manga_title"],
                    thumbnailURL: row["thumbnail_url"],
                    chapterID: row["chapter_id"],
                    chapterName: row["chapter_name"],
                    chapterNumber: row["chapter_number"],
                    lastReadAt: Date(timeIntervalSince1970: row["last_read_at"])
                )
            }
        }
        return ValueObservationStream.make(from: writer, observation: observation)
    }

    public func recordRead(mangaID: Int64, chapterID: Int64, at date: Date) async throws {
        try await writer.write { db in
            let timestamp = date.timeIntervalSince1970
            try db.execute(
                sql: """
                    INSERT INTO reading_history (manga_id, chapter_id, last_read_at, session_duration_seconds)
                    VALUES (?, ?, ?, 0)
                    ON CONFLICT(chapter_id) DO UPDATE SET
                        last_read_at = excluded.last_read_at
                    """,
                arguments: [mangaID, chapterID, timestamp]
            )
            try db.execute(
                sql: "UPDATE manga SET last_viewed_at = ? WHERE id = ?",
                arguments: [timestamp, mangaID]
            )
        }
    }

    public func deleteEntry(id: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM reading_history WHERE id = ?", arguments: [id])
        }
    }

    public func clearAll() async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM reading_history")
        }
    }
}
