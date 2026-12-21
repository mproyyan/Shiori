import Foundation
import GRDB

/// Registers the `v3_extensions` SQLite schema for extension repositories, installed packages, and logs.
public enum DatabaseMigrationV3Extensions {
    public static let identifier = "v3_extensions"

    public static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(identifier) { db in
            try db.execute(sql: """
                CREATE TABLE extension_repo (
                    id              INTEGER PRIMARY KEY AUTOINCREMENT,
                    url             TEXT NOT NULL UNIQUE,
                    name            TEXT,
                    description     TEXT,
                    website_url     TEXT,
                    issue_url       TEXT,
                    signing_key     TEXT,
                    last_fetched_at REAL,
                    last_error      TEXT,
                    extension_count INTEGER NOT NULL DEFAULT 0,
                    is_enabled      INTEGER NOT NULL DEFAULT 1,
                    etag            TEXT
                );

                CREATE TABLE installed_extension (
                    id                  TEXT PRIMARY KEY,
                    repo_id             INTEGER REFERENCES extension_repo(id) ON DELETE SET NULL,
                    name                TEXT NOT NULL,
                    version_name        TEXT NOT NULL,
                    version_code        INTEGER NOT NULL,
                    api_version         TEXT NOT NULL,
                    lang                TEXT NOT NULL,
                    base_url            TEXT,
                    is_nsfw             INTEGER NOT NULL DEFAULT 0,
                    supports_latest     INTEGER NOT NULL DEFAULT 0,
                    allow_insecure_http INTEGER NOT NULL DEFAULT 0,
                    sha256              TEXT NOT NULL,
                    bundle_rel_path     TEXT NOT NULL,
                    icon_rel_path       TEXT,
                    is_enabled          INTEGER NOT NULL DEFAULT 1,
                    issue_url           TEXT,
                    changelog           TEXT,
                    authors_json        TEXT NOT NULL DEFAULT '[]',
                    installed_at        REAL NOT NULL,
                    updated_at          REAL NOT NULL
                );

                CREATE TABLE extension_log (
                    id           INTEGER PRIMARY KEY AUTOINCREMENT,
                    extension_id TEXT NOT NULL,
                    level        TEXT NOT NULL,
                    message      TEXT NOT NULL,
                    stack_trace  TEXT,
                    created_at   REAL NOT NULL
                );

                CREATE INDEX idx_ext_log_lookup ON extension_log(extension_id, created_at DESC);
                """)
        }
    }
}
