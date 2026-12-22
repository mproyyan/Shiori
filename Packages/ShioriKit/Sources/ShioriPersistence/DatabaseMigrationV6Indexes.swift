import Foundation
import GRDB

/// Registers the `v6_indexes` hardening migration with covering and partial indexes for hot queries.
public enum DatabaseMigrationV6Indexes {
    public static let identifier = "v6_indexes"

    public static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration(identifier) { db in
            try db.execute(sql: """
                CREATE INDEX IF NOT EXISTS idx_chapter_updates_recent
                    ON chapter(date_fetched DESC, manga_id);

                CREATE INDEX IF NOT EXISTS idx_manga_favorite_added
                    ON manga(is_favorite, date_added DESC)
                    WHERE is_favorite = 1;

                CREATE INDEX IF NOT EXISTS idx_chapter_manga_downloaded
                    ON chapter(manga_id, is_downloaded)
                    WHERE is_downloaded = 1;

                CREATE INDEX IF NOT EXISTS idx_manga_nonfavorite_preview
                    ON manga(is_favorite, last_viewed_at)
                    WHERE is_favorite = 0;
                """)
        }
    }
}
