import Foundation
import GRDB

/// Registers the `v4_tracking` SQLite schema for tracker accounts, bindings, offline sync queue, and duplicate ignores.
public enum DatabaseMigrationV4Tracking {
    public static let identifier = "v4_tracking"

    public static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(identifier) { db in
            try db.execute(sql: """
                CREATE TABLE tracker_account (
                    service_id     TEXT PRIMARY KEY,
                    username       TEXT NOT NULL,
                    avatar_url     TEXT,
                    user_remote_id TEXT,
                    connected_at   REAL NOT NULL,
                    last_sync_at   REAL
                );

                CREATE TABLE tracker_binding (
                    id                 INTEGER PRIMARY KEY AUTOINCREMENT,
                    manga_id           INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    service_id         TEXT NOT NULL,
                    remote_media_id    TEXT NOT NULL,
                    remote_title       TEXT NOT NULL,
                    remote_url         TEXT,
                    status             INTEGER NOT NULL DEFAULT 1,
                    last_chapter_read  REAL NOT NULL DEFAULT 0,
                    total_chapters     INTEGER,
                    score              REAL NOT NULL DEFAULT 0,
                    started_at         REAL,
                    finished_at        REAL,
                    last_synced_at     REAL,
                    sync_state         INTEGER NOT NULL DEFAULT 0,
                    last_error         TEXT,
                    UNIQUE(manga_id, service_id)
                );

                CREATE TABLE pending_tracker_sync (
                    id              INTEGER PRIMARY KEY AUTOINCREMENT,
                    binding_id      INTEGER NOT NULL REFERENCES tracker_binding(id) ON DELETE CASCADE,
                    payload_json    TEXT NOT NULL,
                    retry_count     INTEGER NOT NULL DEFAULT 0,
                    next_attempt_at REAL NOT NULL,
                    created_at      REAL NOT NULL
                );

                CREATE TABLE duplicate_ignore (
                    manga_id_a INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    manga_id_b INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    created_at REAL NOT NULL,
                    PRIMARY KEY (manga_id_a, manga_id_b),
                    CHECK (manga_id_a < manga_id_b)
                );

                CREATE INDEX idx_tracker_binding_remote ON tracker_binding(service_id, remote_media_id);
                CREATE INDEX idx_pending_sync_due ON pending_tracker_sync(next_attempt_at ASC);
                """)
        }
    }
}
