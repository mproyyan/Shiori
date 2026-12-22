import Foundation
import GRDB
import ShioriCore
import ShioriPersistence
@testable import ShioriSync
import Testing

private final class TestSettingsStore: AppSettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var current: AppSettings

    init(_ settings: AppSettings = AppSettings()) {
        self.current = settings
    }

    func loadSettings() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func saveSettings(_ settings: AppSettings) {
        lock.lock()
        current = settings
        lock.unlock()
    }
}

@Suite("Backup (.shioribk, JSON) and Mihon .tachibk")
struct BackupAndTachibkTests {
    @Test func shioribkRoundTripAndZeroSecretLeak() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriBackupTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let srcDB = try DatabaseManager.makeInMemory()
        let srcSettings = TestSettingsStore(AppSettings(defaultReadingMode: .webtoon))
        let srcBackup = BackupService(databaseManager: srcDB, settingsStore: srcSettings, backupsDirectory: dir)

        let cat = try await GRDBCategoryRepository(databaseManager: srcDB).createCategory(name: "Favorites")
        let manga = try await GRDBMangaRepository(databaseManager: srcDB).upsertManga(
            Manga(sourceID: "fixture", url: "/m/1", title: "Shiori Tale", author: "A. Author", isFavorite: true)
        )
        let mID = try #require(manga.id)
        try await GRDBCategoryRepository(databaseManager: srcDB).assignCategories(mangaID: mID, categoryIDs: [try #require(cat.id)])
        _ = try await GRDBChapterRepository(databaseManager: srcDB).mergeRemoteChapters(
            mangaID: mID,
            chapters: [
                RemoteChapterDTO(url: "/ch/1", name: "Ch 1", chapterNumber: 1),
                RemoteChapterDTO(url: "/ch/2", name: "Ch 2", chapterNumber: 2)
            ]
        )
        let chapters = try await GRDBChapterRepository(databaseManager: srcDB).fetchChapters(mangaID: mID)
        try await GRDBChapterRepository(databaseManager: srcDB).updateProgress(
            chapterID: try #require(chapters[0].id), lastPage: 12, totalPages: 24, isRead: true
        )
        try await GRDBChapterRepository(databaseManager: srcDB).setBookmarked(
            chapterIDs: [try #require(chapters[0].id)], isBookmarked: true
        )
        try await GRDBHistoryRepository(databaseManager: srcDB).recordRead(
            mangaID: mID, chapterID: try #require(chapters[0].id), at: Date(timeIntervalSince1970: 1_700_000_000)
        )
        _ = try await GRDBTrackerRepository(databaseManager: srcDB).upsertBinding(
            TrackerBinding(mangaID: mID, serviceID: .anilist, remoteMediaID: "999", remoteTitle: "Shiori Tale", status: .reading, lastChapterRead: 1, score: 8.5)
        )
        _ = try await GRDBExtensionRepoRepository(databaseManager: srcDB).upsertRepo(
            ExtensionRepo(url: "https://mproyyan.github.io/Shiori-Extensions/index.min.json", name: "Official")
        )

        // Export .shioribk & verify gzip magic + zero secret leakage.
        let archive = try await srcBackup.exportShioriBackup(options: .all, appVersion: "1.0.0")
        #expect(GzipCodec.isGzipped(archive))
        let rawString = String(decoding: try GzipCodec.decompress(archive), as: UTF8.self)
        #expect(!rawString.contains("access_token"))
        #expect(!rawString.contains("refresh_token"))

        // Portable JSON export check.
        let jsonExport = try await srcBackup.exportPortableJSON(appVersion: "1.0.0")
        let jsonDecoder = JSONDecoder()
        jsonDecoder.dateDecodingStrategy = .iso8601
        let decodedJSON = try jsonDecoder.decode(PortableLibraryExportV1.self, from: jsonExport)
        #expect(decodedJSON.entries.count == 1)

        let preview = try await srcBackup.previewBackup(data: archive)
        #expect(preview.format == .shioribk)
        #expect(preview.mangaCount == 1)
        #expect(preview.chapterCount == 2)
        #expect(preview.categoryCount == 1)
        #expect(preview.historyCount == 1)
        #expect(preview.trackingCount == 1)
        #expect(preview.repoCount == 1)

        // Restore onto a clean DB in .replace mode (must create pre-restore.shioribk snapshot).
        let dstDB = try DatabaseManager.makeInMemory()
        let dstSettings = TestSettingsStore(AppSettings(defaultReadingMode: .rightToLeft))
        let dstBackup = BackupService(databaseManager: dstDB, settingsStore: dstSettings, backupsDirectory: dir)
        let report = try await dstBackup.restoreBackup(data: archive, mode: .replace)

        #expect(report.importedManga == 1)
        #expect(report.importedChapters == 2)
        #expect(report.importedHistory == 1)
        #expect(report.importedTrackers == 1)
        #expect(dstSettings.loadSettings().defaultReadingMode == .webtoon)
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "pre-restore.shioribk").path))

        let restoredManga = try #require(
            try await dstDB.writer.read { db in try Int64.fetchOne(db, sql: "SELECT id FROM manga WHERE url = '/m/1'") }
        )
        let restoredChapters = try await GRDBChapterRepository(databaseManager: dstDB).fetchChapters(mangaID: restoredManga)
        #expect(restoredChapters[0].isRead == true)
        #expect(restoredChapters[0].isBookmarked == true)
        #expect(restoredChapters[0].lastPageRead == 12)
        #expect(try await GRDBTrackerRepository(databaseManager: dstDB).fetchBindings(mangaID: restoredManga).first?.remoteMediaID == "999")
    }

    @Test func portableJSONRoundTripAndRetentionPruning() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriAutoBkTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try DatabaseManager.makeInMemory()
        let backup = BackupService(databaseManager: db, settingsStore: TestSettingsStore(), backupsDirectory: dir)
        _ = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/json/1", title: "JSON Manga", isFavorite: true)
        )

        let jsonData = try await backup.exportPortableJSON(appVersion: "1.0.0")
        let dstDB = try DatabaseManager.makeInMemory()
        let dstBackup = BackupService(databaseManager: dstDB, settingsStore: TestSettingsStore(), backupsDirectory: dir)
        let report = try await dstBackup.restoreBackup(data: jsonData, mode: .merge)
        #expect(report.format == .portableJSON)
        #expect(report.importedManga == 1)

        // Create 4 scheduled backups keeping last 3 (different filenames via synthetic pre-existing files).
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for idx in 1...3 {
            let fake = dir.appending(path: "shiori_2025-01-0\(idx)_00-00-00.shioribk")
            try Data([0x1F, 0x8B]).write(to: fake)
        }
        _ = try await backup.runScheduledBackup(retentionCount: 3)
        let remaining = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("shiori_") && $0.pathExtension == "shioribk" }
        #expect(remaining.count == 3)
    }

    @Test func mihonTachibkDecodesWithUnknownFieldForwardCompatibility() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriTachibkTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        // Build a synthetic Mihon gzipped Protobuf backup matching Mihon's Backup.proto wire tags.
        var writer = ProtobufWireWriter()
        // tag 101: backupSources
        writer.writeMessageField(tag: 101) { s in
            s.writeStringField(tag: 1, value: "Old Android Source")
            s.writeInt64Field(tag: 2, value: 987654321)
        }
        // tag 2: backupCategories
        writer.writeMessageField(tag: 2) { c in
            c.writeStringField(tag: 1, value: "Reading")
            c.writeInt64Field(tag: 2, value: 0, omitIfZero: false)
        }
        // tag 1: backupManga
        writer.writeMessageField(tag: 1) { m in
            m.writeInt64Field(tag: 1, value: 987654321)
            m.writeStringField(tag: 2, value: "/title/frieren")
            m.writeStringField(tag: 3, value: "Frieren")
            m.writeStringField(tag: 5, value: "Kanehito Yamada")
            m.writeStringField(tag: 7, value: "Fantasy")
            m.writeInt32Field(tag: 8, value: 1)
            m.writeBoolField(tag: 100, value: true)
            m.writeInt64Field(tag: 17, value: 0, omitIfZero: false)
            // Unknown future Mihon field (tag 999) — must be skipped safely!
            m.writeStringField(tag: 999, value: "future-mihon-field")
            // tag 16: chapter
            m.writeMessageField(tag: 16) { ch in
                ch.writeStringField(tag: 1, value: "/ch/1")
                ch.writeStringField(tag: 2, value: "Chapter 1")
                ch.writeBoolField(tag: 4, value: true)
                ch.writeBoolField(tag: 5, value: true)
                ch.writeInt64Field(tag: 6, value: 15)
                ch.writeFloatField(tag: 9, value: 1.0)
            }
            // tag 104: history
            m.writeMessageField(tag: 104) { h in
                h.writeStringField(tag: 1, value: "/ch/1")
                h.writeInt64Field(tag: 2, value: 1_700_000_000_000)
                h.writeInt64Field(tag: 3, value: 45_000)
            }
            // tag 18: tracking (MAL syncId=1)
            m.writeMessageField(tag: 18) { t in
                t.writeInt32Field(tag: 1, value: 1)
                t.writeInt64Field(tag: 3, value: 126287)
                t.writeStringField(tag: 5, value: "Sousou no Frieren")
                t.writeFloatField(tag: 6, value: 1.0)
                t.writeFloatField(tag: 8, value: 9.0)
                t.writeInt32Field(tag: 9, value: 1)
            }
            // tag 18: tracking (Kitsu syncId=3)
            m.writeMessageField(tag: 18) { t in
                t.writeInt32Field(tag: 1, value: 3)
                t.writeInt64Field(tag: 3, value: 56355)
                t.writeStringField(tag: 5, value: "Sousou no Frieren")
                t.writeFloatField(tag: 6, value: 2.0)
                t.writeFloatField(tag: 8, value: 8.5)
                t.writeInt32Field(tag: 9, value: 1)
            }
            // tag 18: tracking (MangaUpdates syncId=7)
            m.writeMessageField(tag: 18) { t in
                t.writeInt32Field(tag: 1, value: 7)
                t.writeInt64Field(tag: 3, value: 66296374554)
                t.writeStringField(tag: 5, value: "Sousou no Frieren")
                t.writeFloatField(tag: 6, value: 3.0)
                t.writeFloatField(tag: 8, value: 9.0)
                t.writeInt32Field(tag: 9, value: 1)
            }
            // tag 18: unsupported tracker syncId=99 (must warn, not crash)
            m.writeMessageField(tag: 18) { t in
                t.writeInt32Field(tag: 1, value: 99)
                t.writeInt64Field(tag: 3, value: 1)
                t.writeStringField(tag: 5, value: "Unknown Tracker")
            }
        }
        // Top-level unknown field tag 777
        writer.writeInt64Field(tag: 777, value: 42)

        let tachibkData = try GzipCodec.compress(writer.data)

        let db = try DatabaseManager.makeInMemory()
        let service = BackupService(databaseManager: db, settingsStore: TestSettingsStore(), backupsDirectory: dir)
        let preview = try await service.previewBackup(data: tachibkData)
        #expect(preview.format == .tachibk)
        #expect(preview.mangaCount == 1)
        #expect(preview.chapterCount == 1)
        #expect(preview.trackingCount == 3)
        #expect(preview.unmappedSources.contains(where: { $0.contains("Old Android Source") }))

        let report = try await service.restoreBackup(data: tachibkData, mode: .merge)
        #expect(report.importedManga == 1)
        #expect(report.importedTrackers == 3)
        #expect(report.warnings.count == 1)

        let source = try await GRDBSourceRepository(databaseManager: db).fetchSource(id: "mihon.987654321")
        #expect(source?.isEnabled == false)
        #expect(source?.name == "Old Android Source")
    }

    @Test func backupScaleBenchmark5kManga200kChaptersUnder10s() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriScaleBk-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        var payload = BackupPayload(
            format: .shioribk,
            schemaVersion: 1,
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            appVersion: "1.0.0"
        )
        payload.sources = [.init(id: "fixture", name: "Fixture", lang: "en", baseURL: nil, isEnabled: true)]
        payload.manga.reserveCapacity(5_000)

        for m in 0..<5_000 {
            var chapters: [BackupPayload.ChapterItem] = []
            chapters.reserveCapacity(40)
            for c in 0..<40 {
                chapters.append(.init(
                    url: "/m/\(m)/c/\(c)",
                    name: "Ch \(c + 1)",
                    chapterNumber: Double(c + 1),
                    scanlator: nil,
                    dateUploadedMs: 0,
                    dateFetchedMs: 1_700_000_000_000,
                    sourceOrder: Int64(c),
                    isRead: c < 5,
                    isBookmarked: false,
                    lastPageRead: 0
                ))
            }
            payload.manga.append(.init(
                sourceID: "fixture",
                url: "/m/\(m)",
                title: "Series \(m)",
                isFavorite: true,
                chapters: chapters
            ))
        }

        let start = Date()
        let encoded = try ShioriBackupCodec.encode(payload)
        let db = try DatabaseManager.makeInMemory()
        let service = BackupService(databaseManager: db, settingsStore: TestSettingsStore(), backupsDirectory: dir)
        let report = try await service.restoreBackup(data: encoded, mode: .replace, formatHint: .shioribk)
        let elapsed = Date().timeIntervalSince(start)

        #expect(report.importedManga == 5_000)
        #expect(report.importedChapters == 200_000)
        #expect(elapsed <= 10.0)
    }
}
