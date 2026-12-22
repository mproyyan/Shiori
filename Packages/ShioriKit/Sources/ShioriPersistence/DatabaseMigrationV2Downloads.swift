import Foundation
import GRDB

/// Registers the `v2_downloads` SQLite schema for the persistent chapter download queue.
public enum DatabaseMigrationV2Downloads {
    public static let identifier = "v2_downloads"

    public static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(identifier) { db in
            try db.execute(sql: """
                CREATE TABLE download_queue (
                    id                 INTEGER PRIMARY KEY AUTOINCREMENT,
                    chapter_id         INTEGER NOT NULL UNIQUE REFERENCES chapter(id) ON DELETE CASCADE,
                    manga_id           INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    source_id          TEXT NOT NULL,
                    state              INTEGER NOT NULL DEFAULT 0,
                    priority           INTEGER NOT NULL DEFAULT 0,
                    downloaded_pages   INTEGER NOT NULL DEFAULT 0,
                    total_pages        INTEGER NOT NULL DEFAULT 0,
                    bytes_downloaded   INTEGER NOT NULL DEFAULT 0,
                    retry_count        INTEGER NOT NULL DEFAULT 0,
                    last_error_code    TEXT,
                    last_error_message TEXT,
                    enqueued_at        REAL NOT NULL,
                    updated_at         REAL NOT NULL
                );

                CREATE INDEX idx_download_queue_schedule ON download_queue(state, priority ASC, enqueued_at ASC);
                CREATE INDEX idx_download_queue_manga ON download_queue(manga_id);
                """)
        }
    }
}
