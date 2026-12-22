import Foundation
import GRDB

/// Maintenance utilities for SQLite integrity checks, planner optimization, preview pruning, and query-plan audits.
public struct DatabaseMaintenance: Sendable {
    private let writer: any DatabaseWriter
    private let databaseURL: URL?

    public init(databaseManager: DatabaseManager) {
        self.writer = databaseManager.writer
        self.databaseURL = databaseManager.databaseURL
    }

    public init(writer: any DatabaseWriter, databaseURL: URL? = nil) {
        self.writer = writer
        self.databaseURL = databaseURL
    }

    /// Runs `PRAGMA quick_check` and returns SQLite's status lines (`["ok"]` when healthy).
    public func runQuickCheck() async throws -> [String] {
        try await writer.read { db in
            try String.fetchAll(db, sql: "PRAGMA quick_check")
        }
    }

    /// Runs `PRAGMA optimize` to refresh SQLite planner statistics for hot indexes.
    public func runOptimize() async throws {
        try await writer.write { db in
            try db.execute(sql: "PRAGMA optimize")
        }
    }

    /// Deletes stale non-favorite preview manga not linked to history, trackers, or downloaded chapters.
    @discardableResult
    public func pruneStalePreviews(olderThanDays: Int = 30, now: Date = .now) async throws -> Int {
        let cutoff = now.addingTimeInterval(-Double(max(1, olderThanDays)) * 86_400).timeIntervalSince1970
        return try await writer.write { db in
            try db.execute(
                sql: """
                    DELETE FROM manga
                    WHERE is_favorite = 0
                      AND COALESCE(last_viewed_at, last_updated, 0) < ?
                      AND NOT EXISTS (SELECT 1 FROM reading_history h WHERE h.manga_id = manga.id)
                      AND NOT EXISTS (SELECT 1 FROM tracker_binding t WHERE t.manga_id = manga.id)
                      AND NOT EXISTS (SELECT 1 FROM chapter c WHERE c.manga_id = manga.id AND c.is_downloaded = 1)
                    """,
                arguments: [cutoff]
            )
            return db.changesCount
        }
    }

    /// Returns total on-disk footprint across `.sqlite`, `-wal`, and `-shm` files (`0` for in-memory DBs).
    public func databaseFileSizeBytes() -> Int64 {
        guard let databaseURL else { return 0 }
        let fm = FileManager.default
        let basePath = databaseURL.path(percentEncoded: false)
        let paths = [basePath, "\(basePath)-wal", "\(basePath)-shm"]
        var total: Int64 = 0
        for path in paths {
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? NSNumber else {
                continue
            }
            total += size.int64Value
        }
        return total
    }

    /// Returns SQLite `EXPLAIN QUERY PLAN` detail lines for auditing index utilization.
    public func explainQueryPlan(
        sql: String,
        arguments: StatementArguments = StatementArguments()
    ) async throws -> [String] {
        try await writer.read { db in
            let rows = try Row.fetchAll(db, sql: "EXPLAIN QUERY PLAN \(sql)", arguments: arguments)
            return rows.compactMap { $0["detail"] as? String }
        }
    }
}
