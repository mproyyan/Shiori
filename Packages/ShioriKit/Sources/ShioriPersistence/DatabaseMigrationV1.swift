import Foundation
import GRDB

/// Registers the `v1_initial` SQLite schema, indexes, FTS5 table, triggers, and reserved sources.
public enum DatabaseMigrationV1 {
    public static let identifier = "v1_initial"

    public static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(identifier) { db in
            try db.execute(sql: """
                CREATE TABLE manga_source (
                    id              TEXT PRIMARY KEY,
                    name            TEXT NOT NULL,
                    lang            TEXT NOT NULL,
                    base_url        TEXT,
                    is_nsfw         INTEGER NOT NULL DEFAULT 0,
                    supports_latest INTEGER NOT NULL DEFAULT 0,
                    version_name    TEXT NOT NULL DEFAULT '0.0.0',
                    version_code    INTEGER NOT NULL DEFAULT 0,
                    is_enabled      INTEGER NOT NULL DEFAULT 1,
                    is_pinned       INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE manga (
                    id                    INTEGER PRIMARY KEY AUTOINCREMENT,
                    source_id             TEXT NOT NULL REFERENCES manga_source(id) ON DELETE RESTRICT,
                    url                   TEXT NOT NULL,
                    title                 TEXT NOT NULL,
                    alt_titles_json       TEXT NOT NULL DEFAULT '[]',
                    author                TEXT,
                    artist                TEXT,
                    description           TEXT,
                    genres_json           TEXT NOT NULL DEFAULT '[]',
                    status                INTEGER NOT NULL DEFAULT 0,
                    thumbnail_url         TEXT,
                    is_favorite           INTEGER NOT NULL DEFAULT 0,
                    date_added            REAL,
                    last_updated          REAL,
                    last_viewed_at        REAL,
                    reading_mode_override INTEGER,
                    update_strategy       INTEGER NOT NULL DEFAULT 0,
                    viewer_flags          INTEGER NOT NULL DEFAULT 0,
                    UNIQUE(source_id, url)
                );

                CREATE TABLE chapter (
                    id               INTEGER PRIMARY KEY AUTOINCREMENT,
                    manga_id         INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    url              TEXT NOT NULL,
                    name             TEXT NOT NULL,
                    chapter_number   REAL NOT NULL DEFAULT -1.0,
                    scanlator        TEXT,
                    date_uploaded    REAL,
                    date_fetched     REAL NOT NULL,
                    source_order     INTEGER NOT NULL DEFAULT 0,
                    is_read          INTEGER NOT NULL DEFAULT 0,
                    is_bookmarked    INTEGER NOT NULL DEFAULT 0,
                    last_page_read   INTEGER NOT NULL DEFAULT 0,
                    total_pages      INTEGER,
                    is_downloaded    INTEGER NOT NULL DEFAULT 0,
                    download_bytes   INTEGER NOT NULL DEFAULT 0,
                    UNIQUE(manga_id, url)
                );

                CREATE TABLE category (
                    id         INTEGER PRIMARY KEY AUTOINCREMENT,
                    name       TEXT NOT NULL COLLATE NOCASE UNIQUE,
                    sort_order INTEGER NOT NULL DEFAULT 0,
                    flags      INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE manga_category (
                    manga_id    INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    category_id INTEGER NOT NULL REFERENCES category(id) ON DELETE CASCADE,
                    PRIMARY KEY (manga_id, category_id)
                );

                CREATE TABLE reading_history (
                    id                       INTEGER PRIMARY KEY AUTOINCREMENT,
                    manga_id                 INTEGER NOT NULL REFERENCES manga(id) ON DELETE CASCADE,
                    chapter_id               INTEGER NOT NULL REFERENCES chapter(id) ON DELETE CASCADE,
                    last_read_at             REAL NOT NULL,
                    session_duration_seconds INTEGER NOT NULL DEFAULT 0,
                    UNIQUE(chapter_id)
                );

                CREATE INDEX idx_manga_favorite ON manga(is_favorite, title);
                CREATE INDEX idx_manga_source ON manga(source_id);
                CREATE INDEX idx_chapter_manga_unread ON chapter(manga_id, is_read, chapter_number);
                CREATE INDEX idx_chapter_manga_order ON chapter(manga_id, source_order);
                CREATE INDEX idx_history_last_read ON reading_history(last_read_at DESC);
                CREATE INDEX idx_manga_category_cat ON manga_category(category_id, manga_id);

                CREATE VIRTUAL TABLE manga_fts USING fts5(
                    title, alt_titles_json, author, artist, genres_json,
                    content='manga', content_rowid='id',
                    tokenize='unicode61 remove_diacritics 2'
                );

                CREATE TRIGGER manga_ai AFTER INSERT ON manga BEGIN
                    INSERT INTO manga_fts(rowid, title, alt_titles_json, author, artist, genres_json)
                    VALUES (new.id, new.title, new.alt_titles_json, new.author, new.artist, new.genres_json);
                END;

                CREATE TRIGGER manga_ad AFTER DELETE ON manga BEGIN
                    INSERT INTO manga_fts(manga_fts, rowid, title, alt_titles_json, author, artist, genres_json)
                    VALUES ('delete', old.id, old.title, old.alt_titles_json, old.author, old.artist, old.genres_json);
                END;

                CREATE TRIGGER manga_au AFTER UPDATE OF title, alt_titles_json, author, artist, genres_json ON manga BEGIN
                    INSERT INTO manga_fts(manga_fts, rowid, title, alt_titles_json, author, artist, genres_json)
                    VALUES ('delete', old.id, old.title, old.alt_titles_json, old.author, old.artist, old.genres_json);
                    INSERT INTO manga_fts(rowid, title, alt_titles_json, author, artist, genres_json)
                    VALUES (new.id, new.title, new.alt_titles_json, new.author, new.artist, new.genres_json);
                END;

                INSERT INTO manga_source (id, name, lang, is_nsfw, supports_latest, version_name, version_code, is_enabled, is_pinned)
                VALUES ('local', 'Local Source', 'all', 0, 0, '1.0.0', 10000, 1, 0);

                INSERT INTO manga_source (id, name, lang, is_nsfw, supports_latest, version_name, version_code, is_enabled, is_pinned)
                VALUES ('fixture', 'Demo Fixtures', 'en', 0, 0, '1.0.0', 10000, 1, 0);
                """)
        }
    }
}
