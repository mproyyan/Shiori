import Foundation
import GRDB
import ShioriCore
import ShioriPersistence

/// Orchestrates `.shioribk` Protobuf backups, portable JSON export/import, Mihon `.tachibk` imports, and retention pruning.
public actor BackupService {
    public let databaseManager: DatabaseManager
    public let settingsStore: any AppSettingsStore
    public let backupsDirectory: URL

    public init(
        databaseManager: DatabaseManager,
        settingsStore: any AppSettingsStore,
        backupsDirectory: URL? = nil
    ) {
        self.databaseManager = databaseManager
        self.settingsStore = settingsStore
        self.backupsDirectory = backupsDirectory ?? URL.documentsDirectory
            .appending(path: "Backups", directoryHint: .isDirectory)
    }

    public func exportShioriBackup(
        options: BackupSectionOptions = .all,
        appVersion: String = "1.0.0"
    ) async throws -> Data {
        let payload = try await buildPayload(options: options, appVersion: appVersion)
        return try ShioriBackupCodec.encode(payload)
    }

    public func exportPortableJSON(appVersion: String = "1.0.0") async throws -> Data {
        let export = try await databaseManager.writer.read { db -> PortableLibraryExportV1 in
            let catNamesByID = Dictionary(
                uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT id, name FROM category").map {
                    ($0["id"] as Int64, $0["name"] as String)
                }
            )
            let mangaRows = try Row.fetchAll(db, sql: "SELECT * FROM manga WHERE is_favorite = 1 ORDER BY title COLLATE NOCASE ASC")
            var entries: [PortableLibraryExportV1.Entry] = []
            entries.reserveCapacity(mangaRows.count)

            for row in mangaRows {
                let mangaID: Int64 = row["id"]
                let catIDs = try Int64.fetchAll(db, sql: "SELECT category_id FROM manga_category WHERE manga_id = ?", arguments: [mangaID])
                let cats = catIDs.compactMap { catNamesByID[$0] }.sorted()
                let totalCh = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM chapter WHERE manga_id = ?", arguments: [mangaID]) ?? 0
                let readCh = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM chapter WHERE manga_id = ? AND is_read = 1", arguments: [mangaID]) ?? 0
                let trackerRows = try Row.fetchAll(db, sql: "SELECT service_id, remote_media_id, status, last_chapter_read, score FROM tracker_binding WHERE manga_id = ?", arguments: [mangaID])
                let trackers = trackerRows.map {
                    PortableLibraryExportV1.TrackerRef(
                        serviceID: $0["service_id"],
                        remoteMediaID: $0["remote_media_id"],
                        status: $0["status"],
                        lastChapterRead: $0["last_chapter_read"],
                        score: $0["score"]
                    )
                }
                entries.append(
                    PortableLibraryExportV1.Entry(
                        sourceID: row["source_id"],
                        url: row["url"],
                        title: row["title"],
                        author: row["author"],
                        status: row["status"],
                        isFavorite: row["is_favorite"],
                        categories: cats,
                        readChapters: readCh,
                        totalChapters: totalCh,
                        trackers: trackers
                    )
                )
            }

            return PortableLibraryExportV1(
                version: 1,
                createdAt: Date(),
                appVersion: appVersion,
                entries: entries
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(export)
    }

    public func previewBackup(data: Data, formatHint: BackupFormat? = nil) async throws -> BackupPreviewSummary {
        let payload = try decodeAny(data: data, formatHint: formatHint)
        return BackupPreviewSummary(
            format: payload.format,
            createdAt: payload.createdAtMs > 0 ? Date(timeIntervalSince1970: Double(payload.createdAtMs) / 1000.0) : nil,
            appVersion: payload.appVersion.isEmpty ? nil : payload.appVersion,
            mangaCount: payload.manga.count,
            chapterCount: payload.manga.reduce(0) { $0 + $1.chapters.count },
            categoryCount: payload.categories.count,
            historyCount: payload.manga.reduce(0) { $0 + $1.history.count },
            trackingCount: payload.manga.reduce(0) { $0 + $1.tracking.count },
            repoCount: payload.repos.count,
            unmappedSources: payload.unmappedSources
        )
    }

    public func restoreBackup(
        data: Data,
        mode: BackupRestoreMode,
        formatHint: BackupFormat? = nil
    ) async throws -> BackupImportReport {
        let payload = try decodeAny(data: data, formatHint: formatHint)

        // Create pre-restore safety snapshot before any destructive replace.
        if mode == .replace {
            let safetyData = try await exportShioriBackup(options: .all, appVersion: "pre-restore")
            try FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
            let safetyURL = backupsDirectory.appending(path: "pre-restore.shioribk")
            try safetyData.write(to: safetyURL, options: .atomic)
        }

        let report = try await applyPayload(payload, mode: mode)

        if let settingsJSON = payload.preferences["app_settings_json"],
           let settingsData = settingsJSON.data(using: .utf8),
           let decodedSettings = try? JSONDecoder().decode(AppSettings.self, from: settingsData) {
            settingsStore.saveSettings(decodedSettings)
        }

        return report
    }

    /// Creates a timestamped `.shioribk` archive and prunes older scheduled files beyond `retentionCount`.
    @discardableResult
    public func runScheduledBackup(
        retentionCount: Int = 5,
        appVersion: String = "1.0.0"
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
        let data = try await exportShioriBackup(options: .all, appVersion: appVersion)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let filename = "shiori_\(formatter.string(from: Date())).shioribk"
        let targetURL = backupsDirectory.appending(path: filename)
        try data.write(to: targetURL, options: .atomic)

        let keep = max(1, retentionCount)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: backupsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let scheduled = files
            .filter { $0.lastPathComponent.hasPrefix("shiori_") && $0.pathExtension == "shioribk" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        if scheduled.count > keep {
            for obsolete in scheduled.dropFirst(keep) {
                try? FileManager.default.removeItem(at: obsolete)
            }
        }
        return targetURL
    }

    // MARK: - Payload Build & Decode

    private func buildPayload(options: BackupSectionOptions, appVersion: String) async throws -> BackupPayload {
        let initialPreferences: [String: String]
        if options.includeSettings {
            let settings = settingsStore.loadSettings()
            if let data = try? JSONEncoder().encode(settings),
               let json = String(data: data, encoding: .utf8) {
                initialPreferences = ["app_settings_json": json]
            } else {
                initialPreferences = [:]
            }
        } else {
            initialPreferences = [:]
        }

        return try await databaseManager.writer.read { db -> BackupPayload in
            var payload = BackupPayload(
                format: .shioribk,
                schemaVersion: Int(ShioriBackupCodec.currentSchemaVersion),
                createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                appVersion: appVersion,
                preferences: initialPreferences
            )

            var categoryOrderByID: [Int64: Int64] = [:]
            if options.includeCategories {
                let rows = try Row.fetchAll(db, sql: "SELECT id, name, sort_order FROM category ORDER BY sort_order ASC, id ASC")
                for row in rows {
                    let id: Int64 = row["id"]
                    let order: Int64 = row["sort_order"]
                    categoryOrderByID[id] = order
                    payload.categories.append(.init(name: row["name"], sortOrder: order))
                }
            }

            let sourceRows = try Row.fetchAll(db, sql: "SELECT id, name, lang, base_url, is_enabled FROM manga_source")
            for row in sourceRows {
                payload.sources.append(.init(
                    id: row["id"],
                    name: row["name"],
                    lang: row["lang"],
                    baseURL: row["base_url"],
                    isEnabled: row["is_enabled"]
                ))
            }

            if options.includeExtensionRepos {
                let repoRows = try Row.fetchAll(db, sql: "SELECT url, name FROM extension_repo")
                for row in repoRows {
                    payload.repos.append(.init(url: row["url"], name: row["name"]))
                }
            }

            guard options.includeManga else { return payload }

            let mangaRows = try Row.fetchAll(db, sql: "SELECT * FROM manga WHERE is_favorite = 1 ORDER BY id ASC")
            var mangaIndexByID: [Int64: Int] = [:]
            payload.manga.reserveCapacity(mangaRows.count)

            for row in mangaRows {
                let id: Int64 = row["id"]
                mangaIndexByID[id] = payload.manga.count
                let altTitles = Self.decodeStringArray(row["alt_titles_json"] as String? ?? "[]")
                let genres = Self.decodeStringArray(row["genres_json"] as String? ?? "[]")
                let dateAddedSec: Double? = row["date_added"]
                let readingMode: Int? = row["reading_mode_override"]

                payload.manga.append(
                    BackupPayload.MangaItem(
                        sourceID: row["source_id"],
                        url: row["url"],
                        title: row["title"],
                        altTitles: altTitles,
                        author: row["author"],
                        artist: row["artist"],
                        description: row["description"],
                        genres: genres,
                        status: row["status"],
                        thumbnailURL: row["thumbnail_url"],
                        isFavorite: row["is_favorite"],
                        dateAddedMs: dateAddedSec.map { Int64($0 * 1000) } ?? 0,
                        readingModeOverride: readingMode ?? -1
                    )
                )
            }

            if options.includeCategories {
                let linkRows = try Row.fetchAll(db, sql: "SELECT manga_id, category_id FROM manga_category")
                for row in linkRows {
                    let mID: Int64 = row["manga_id"]
                    let cID: Int64 = row["category_id"]
                    if let idx = mangaIndexByID[mID], let order = categoryOrderByID[cID] {
                        payload.manga[idx].categoryOrders.append(order)
                    }
                }
            }

            if options.includeChapters {
                let chapterRows = try Row.fetchAll(db, sql: "SELECT * FROM chapter ORDER BY manga_id ASC, source_order ASC")
                for row in chapterRows {
                    let mID: Int64 = row["manga_id"]
                    guard let idx = mangaIndexByID[mID] else { continue }
                    let uploaded: Double? = row["date_uploaded"]
                    let fetched: Double = row["date_fetched"]
                    payload.manga[idx].chapters.append(.init(
                        url: row["url"],
                        name: row["name"],
                        chapterNumber: row["chapter_number"],
                        scanlator: row["scanlator"],
                        dateUploadedMs: uploaded.map { Int64($0 * 1000) } ?? 0,
                        dateFetchedMs: Int64(fetched * 1000),
                        sourceOrder: Int64(row["source_order"] as Int),
                        isRead: row["is_read"],
                        isBookmarked: row["is_bookmarked"],
                        lastPageRead: Int64(row["last_page_read"] as Int)
                    ))
                }
            }

            if options.includeHistory {
                let histRows = try Row.fetchAll(db, sql: """
                    SELECT h.manga_id, c.url AS chapter_url, h.last_read_at, h.session_duration_seconds
                    FROM reading_history h
                    JOIN chapter c ON c.id = h.chapter_id
                    """)
                for row in histRows {
                    let mID: Int64 = row["manga_id"]
                    guard let idx = mangaIndexByID[mID] else { continue }
                    let lastReadSec: Double = row["last_read_at"]
                    payload.manga[idx].history.append(.init(
                        chapterURL: row["chapter_url"],
                        lastReadMs: Int64(lastReadSec * 1000),
                        durationSeconds: Int64(row["session_duration_seconds"] as Int)
                    ))
                }
            }

            if options.includeTracking {
                let trackerRows = try Row.fetchAll(db, sql: "SELECT * FROM tracker_binding")
                for row in trackerRows {
                    let mID: Int64 = row["manga_id"]
                    guard let idx = mangaIndexByID[mID] else { continue }
                    let startedSec: Double? = row["started_at"]
                    let finishedSec: Double? = row["finished_at"]
                    payload.manga[idx].tracking.append(.init(
                        serviceID: row["service_id"],
                        remoteMediaID: row["remote_media_id"],
                        title: row["remote_title"],
                        remoteURL: row["remote_url"],
                        status: row["status"],
                        lastChapterRead: row["last_chapter_read"],
                        totalChapters: row["total_chapters"],
                        score: row["score"],
                        startedAtMs: startedSec.map { Int64($0 * 1000) } ?? 0,
                        finishedAtMs: finishedSec.map { Int64($0 * 1000) } ?? 0
                    ))
                }
            }

            return payload
        }
    }

    private func decodeAny(data: Data, formatHint: BackupFormat?) throws -> BackupPayload {
        if formatHint == .tachibk {
            return try TachibkDecoder.decode(data)
        }
        if formatHint == .shioribk {
            return try ShioriBackupCodec.decode(data)
        }
        if formatHint == .portableJSON {
            return try decodePortableJSON(data)
        }

        // Auto-detect JSON vs gzipped Protobuf (.shioribk vs .tachibk).
        if let first = data.first, first == UInt8(ascii: "{") {
            return try decodePortableJSON(data)
        }
        do {
            return try ShioriBackupCodec.decode(data)
        } catch {
            return try TachibkDecoder.decode(data)
        }
    }

    private func decodePortableJSON(_ data: Data) throws -> BackupPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export: PortableLibraryExportV1
        do {
            export = try decoder.decode(PortableLibraryExportV1.self, from: data)
        } catch {
            throw BackupError.invalidFormat("Invalid portable JSON: \(error.localizedDescription)")
        }
        guard export.version == 1 else {
            throw BackupError.unsupportedSchemaVersion(export.version)
        }

        var categoryOrder: [String: Int64] = [:]
        var categories: [BackupPayload.CategoryItem] = []
        var mangaItems: [BackupPayload.MangaItem] = []

        for entry in export.entries {
            var orders: [Int64] = []
            for catName in entry.categories {
                if let existing = categoryOrder[catName] {
                    orders.append(existing)
                } else {
                    let order = Int64(categories.count)
                    categoryOrder[catName] = order
                    categories.append(.init(name: catName, sortOrder: order))
                    orders.append(order)
                }
            }
            let trackers = entry.trackers.map {
                BackupPayload.TrackingItem(
                    serviceID: $0.serviceID,
                    remoteMediaID: $0.remoteMediaID,
                    title: entry.title,
                    remoteURL: nil,
                    status: $0.status,
                    lastChapterRead: $0.lastChapterRead,
                    totalChapters: nil,
                    score: $0.score,
                    startedAtMs: 0,
                    finishedAtMs: 0
                )
            }
            mangaItems.append(
                BackupPayload.MangaItem(
                    sourceID: entry.sourceID,
                    url: entry.url,
                    title: entry.title,
                    author: entry.author,
                    status: entry.status,
                    isFavorite: entry.isFavorite,
                    categoryOrders: orders,
                    tracking: trackers
                )
            )
        }

        return BackupPayload(
            format: .portableJSON,
            schemaVersion: export.version,
            createdAtMs: Int64(export.createdAt.timeIntervalSince1970 * 1000),
            appVersion: export.appVersion,
            categories: categories,
            manga: mangaItems
        )
    }

    // MARK: - Transactional Apply

    private func applyPayload(_ payload: BackupPayload, mode: BackupRestoreMode) async throws -> BackupImportReport {
        try await databaseManager.writer.write { db in
            if mode == .replace {
                try db.execute(sql: "DELETE FROM reading_history")
                try db.execute(sql: "DELETE FROM pending_tracker_sync")
                try db.execute(sql: "DELETE FROM tracker_binding")
                try db.execute(sql: "DELETE FROM manga_category")
                try db.execute(sql: "DELETE FROM duplicate_ignore")
                try db.execute(sql: "DELETE FROM chapter")
                try db.execute(sql: "DELETE FROM manga")
                try db.execute(sql: "DELETE FROM category")
            }

            // 1. Sources (never remove reserved 'local' or 'fixture').
            let sourceStmt = try db.makeStatement(sql: """
                INSERT OR IGNORE INTO manga_source (id, name, lang, base_url, is_enabled)
                VALUES (?, ?, ?, ?, ?)
                """)
            for source in payload.sources {
                try sourceStmt.execute(arguments: [source.id, source.name, source.lang, source.baseURL, source.isEnabled])
            }

            // 2. Extension repos.
            let repoStmt = try db.makeStatement(sql: """
                INSERT OR IGNORE INTO extension_repo (url, name)
                VALUES (?, ?)
                """)
            for repo in payload.repos {
                try repoStmt.execute(arguments: [repo.url, repo.name])
            }

            // 3. Categories.
            var categoryIDByOrder: [Int64: Int64] = [:]
            var importedCategories = 0
            for cat in payload.categories {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO category (name, sort_order) VALUES (?, ?)",
                    arguments: [cat.name, Int(cat.sortOrder)]
                )
                if let catID = try Int64.fetchOne(db, sql: "SELECT id FROM category WHERE name = ? COLLATE NOCASE", arguments: [cat.name]) {
                    categoryIDByOrder[cat.sortOrder] = catID
                    importedCategories += 1
                }
            }

            // Prepared statements for fast bulk inserts (5k manga / 200k chapters).
            let mangaUpsertStmt = try db.makeStatement(sql: """
                INSERT INTO manga (
                    source_id, url, title, alt_titles_json, author, artist, description,
                    genres_json, status, thumbnail_url, is_favorite, date_added, reading_mode_override
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(source_id, url) DO UPDATE SET
                    title = excluded.title,
                    is_favorite = CASE WHEN excluded.is_favorite = 1 THEN 1 ELSE manga.is_favorite END,
                    author = COALESCE(excluded.author, manga.author),
                    artist = COALESCE(excluded.artist, manga.artist),
                    description = COALESCE(excluded.description, manga.description),
                    thumbnail_url = COALESCE(excluded.thumbnail_url, manga.thumbnail_url)
                """)
            let mangaLookupStmt = try db.makeStatement(sql: "SELECT id FROM manga WHERE source_id = ? AND url = ?")
            let linkStmt = try db.makeStatement(sql: "INSERT OR IGNORE INTO manga_category (manga_id, category_id) VALUES (?, ?)")
            let chapterUpsertStmt = try db.makeStatement(sql: """
                INSERT INTO chapter (
                    manga_id, url, name, chapter_number, scanlator, date_uploaded,
                    date_fetched, source_order, is_read, is_bookmarked, last_page_read
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(manga_id, url) DO UPDATE SET
                    name = excluded.name,
                    chapter_number = excluded.chapter_number,
                    scanlator = COALESCE(excluded.scanlator, chapter.scanlator),
                    is_read = MAX(chapter.is_read, excluded.is_read),
                    is_bookmarked = MAX(chapter.is_bookmarked, excluded.is_bookmarked),
                    last_page_read = MAX(chapter.last_page_read, excluded.last_page_read)
                """)
            let chapterLookupStmt = try db.makeStatement(sql: "SELECT id FROM chapter WHERE manga_id = ? AND url = ?")
            let historyUpsertStmt = try db.makeStatement(sql: """
                INSERT INTO reading_history (manga_id, chapter_id, last_read_at, session_duration_seconds)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(chapter_id) DO UPDATE SET
                    last_read_at = MAX(reading_history.last_read_at, excluded.last_read_at),
                    session_duration_seconds = MAX(reading_history.session_duration_seconds, excluded.session_duration_seconds)
                """)
            let trackerUpsertStmt = try db.makeStatement(sql: """
                INSERT INTO tracker_binding (
                    manga_id, service_id, remote_media_id, remote_title, remote_url,
                    status, last_chapter_read, total_chapters, score, started_at, finished_at, sync_state
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
                ON CONFLICT(manga_id, service_id) DO UPDATE SET
                    remote_media_id = excluded.remote_media_id,
                    remote_title = excluded.remote_title,
                    status = excluded.status,
                    last_chapter_read = MAX(tracker_binding.last_chapter_read, excluded.last_chapter_read),
                    score = excluded.score
                """)

            var importedManga = 0
            var importedChapters = 0
            var importedHistory = 0
            var importedTrackers = 0
            var ensuredSourceIDs = Set(payload.sources.map(\.id))

            for item in payload.manga {
                if !ensuredSourceIDs.contains(item.sourceID) {
                    try sourceStmt.execute(arguments: [item.sourceID, item.sourceID, "all", nil, false])
                    ensuredSourceIDs.insert(item.sourceID)
                }

                let altJSON = Self.encodeStringArray(item.altTitles)
                let genresJSON = Self.encodeStringArray(item.genres)
                let dateAdded: Double? = item.dateAddedMs > 0 ? Double(item.dateAddedMs) / 1000.0 : nil
                let readingMode: Int? = item.readingModeOverride >= 0 ? item.readingModeOverride : nil

                try mangaUpsertStmt.execute(arguments: [
                    item.sourceID, item.url, item.title, altJSON, item.author, item.artist,
                    item.description, genresJSON, item.status, item.thumbnailURL,
                    item.isFavorite, dateAdded, readingMode
                ])
                guard let mangaID = try Int64.fetchOne(mangaLookupStmt, arguments: [item.sourceID, item.url]) else {
                    continue
                }
                importedManga += 1

                for order in item.categoryOrders {
                    if let catID = categoryIDByOrder[order] {
                        try linkStmt.execute(arguments: [mangaID, catID])
                    }
                }

                let nowSec = Date().timeIntervalSince1970
                for ch in item.chapters {
                    let uploaded: Double? = ch.dateUploadedMs > 0 ? Double(ch.dateUploadedMs) / 1000.0 : nil
                    let fetched: Double = ch.dateFetchedMs > 0 ? Double(ch.dateFetchedMs) / 1000.0 : nowSec
                    try chapterUpsertStmt.execute(arguments: [
                        mangaID, ch.url, ch.name, ch.chapterNumber, ch.scanlator,
                        uploaded, fetched, Int(ch.sourceOrder), ch.isRead, ch.isBookmarked, Int(ch.lastPageRead)
                    ])
                    importedChapters += 1
                }

                for h in item.history {
                    guard let chID = try Int64.fetchOne(chapterLookupStmt, arguments: [mangaID, h.chapterURL]) else {
                        continue
                    }
                    let lastReadSec = h.lastReadMs > 0 ? Double(h.lastReadMs) / 1000.0 : nowSec
                    try historyUpsertStmt.execute(arguments: [mangaID, chID, lastReadSec, Int(h.durationSeconds)])
                    importedHistory += 1
                }

                for tr in item.tracking {
                    let started: Double? = tr.startedAtMs > 0 ? Double(tr.startedAtMs) / 1000.0 : nil
                    let finished: Double? = tr.finishedAtMs > 0 ? Double(tr.finishedAtMs) / 1000.0 : nil
                    try trackerUpsertStmt.execute(arguments: [
                        mangaID, tr.serviceID, tr.remoteMediaID, tr.title, tr.remoteURL,
                        tr.status, tr.lastChapterRead, tr.totalChapters, tr.score, started, finished
                    ])
                    importedTrackers += 1
                }
            }

            return BackupImportReport(
                format: payload.format,
                mode: mode,
                importedManga: importedManga,
                importedChapters: importedChapters,
                importedCategories: importedCategories,
                importedHistory: importedHistory,
                importedTrackers: importedTrackers,
                importedRepos: payload.repos.count,
                unmappedSources: payload.unmappedSources,
                warnings: payload.warnings
            )
        }
    }

    private static func encodeStringArray(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    private static func decodeStringArray(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return arr
    }
}
