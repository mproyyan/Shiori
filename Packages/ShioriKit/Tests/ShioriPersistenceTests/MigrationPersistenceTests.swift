import Foundation
import GRDB
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("Migration Persistence")
struct MigrationPersistenceTests {
    @Test("Orders unmapped Mihon and disabled sources first")
    func migrationSourceOrdering() async throws {
        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        try await sourceRepo.upsertSource(MangaSource(id: "mihon.999", name: "Old Android Source", lang: "en", isEnabled: false))
        try await sourceRepo.upsertSource(MangaSource(id: "en.disabled", name: "Disabled Ext", lang: "en", isEnabled: false))
        try await sourceRepo.upsertSource(MangaSource(id: "en.active", name: "Active Ext", lang: "en", isEnabled: true))

        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.active", url: "/1", title: "A", isFavorite: true))
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.active", url: "/2", title: "B", isFavorite: true))
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.active", url: "/3", title: "C", isFavorite: true))
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "mihon.999", url: "/m1", title: "Mihon One", isFavorite: true))
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.disabled", url: "/d1", title: "Disabled One", isFavorite: true))
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.disabled", url: "/d2", title: "Disabled Two", isFavorite: true))
        // Non-favorite must be excluded.
        _ = try await mangaRepo.upsertManga(Manga(sourceID: "en.active", url: "/preview", title: "Preview", isFavorite: false))

        let sources = try await migrationRepo.fetchMigrationSources()
        #expect(sources.count == 3)
        #expect(sources[0].id == "en.disabled")
        #expect(sources[0].isUnmapped == true)
        #expect(sources[0].mangaCount == 2)
        #expect(sources[1].id == "mihon.999")
        #expect(sources[1].isUnmapped == true)
        #expect(sources[2].id == "en.active")
        #expect(sources[2].isUnmapped == false)
        #expect(sources[2].mangaCount == 3)
    }

    @Test("Transfers chapters, history, categories, trackers, pending sync FK, and settings in migrate mode")
    func executeMigrationMoveTransfersAllState() async throws {
        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let catRepo = GRDBCategoryRepository(databaseManager: db)
        let historyRepo = GRDBHistoryRepository(databaseManager: db)
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        try await sourceRepo.upsertSource(MangaSource(id: "mihon.123", name: "Mihon Src", lang: "en", isEnabled: false))
        try await sourceRepo.upsertSource(MangaSource(id: "en.target", name: "Target Src", lang: "en", isEnabled: true))

        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let srcManga = try await mangaRepo.upsertManga(
            Manga(
                sourceID: "mihon.123",
                url: "/old/frieren",
                title: "Frieren",
                isFavorite: true,
                dateAdded: oldDate,
                readingModeOverride: .webtoon
            )
        )
        let srcID = try #require(srcManga.id)
        let tgtManga = try await mangaRepo.upsertManga(
            Manga(sourceID: "en.target", url: "/new/frieren", title: "Sousou no Frieren", isFavorite: false)
        )
        let tgtID = try #require(tgtManga.id)

        let cat1 = try await catRepo.createCategory(name: "Reading")
        let cat2 = try await catRepo.createCategory(name: "Favorites")
        try await catRepo.assignCategories(mangaID: srcID, categoryIDs: [try #require(cat1.id), try #require(cat2.id)])

        // Source chapter 1.5 uses Float32-style precision; chapter 2 matches by name fallback.
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: srcID,
            chapters: [
                RemoteChapterDTO(url: "/o/1", name: "Ch 1", chapterNumber: 1.0),
                RemoteChapterDTO(url: "/o/1.5", name: "Extra 1.5", chapterNumber: 1.5000001),
                RemoteChapterDTO(url: "/o/sp", name: "Special Prologue", chapterNumber: -1.0)
            ]
        )
        let srcChapters = try await chapterRepo.fetchChapters(mangaID: srcID)
        let srcCh1 = try #require(srcChapters.first { $0.url == "/o/1" }?.id)
        let srcCh15 = try #require(srcChapters.first { $0.url == "/o/1.5" }?.id)
        let srcChSp = try #require(srcChapters.first { $0.url == "/o/sp" }?.id)
        try await chapterRepo.updateProgress(chapterID: srcCh1, lastPage: 18, totalPages: 20, isRead: true)
        try await chapterRepo.setBookmarked(chapterIDs: [srcCh15], isBookmarked: true)
        try await chapterRepo.updateProgress(chapterID: srcChSp, lastPage: 4, totalPages: 10, isRead: false)
        let readAt = Date(timeIntervalSince1970: 1_750_000_000)
        try await historyRepo.recordRead(mangaID: srcID, chapterID: srcCh1, at: readAt)

        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: tgtID,
            chapters: [
                RemoteChapterDTO(url: "/n/1", name: "Chapter 1", chapterNumber: 1.0),
                RemoteChapterDTO(url: "/n/1.5", name: "Ch 1.5", chapterNumber: 1.5),
                RemoteChapterDTO(url: "/n/sp", name: "Special Prologue", chapterNumber: -1.0),
                RemoteChapterDTO(url: "/n/2", name: "Chapter 2", chapterNumber: 2.0)
            ]
        )

        // Tracker binding + pending_tracker_sync FK must move without breaking.
        let binding = try await trackerRepo.upsertBinding(
            TrackerBinding(mangaID: srcID, serviceID: .anilist, remoteMediaID: "12345", remoteTitle: "Frieren", lastChapterRead: 1)
        )
        let bindingID = try #require(binding.id)
        _ = try await trackerRepo.enqueuePendingSync(
            PendingTrackerSync(bindingID: bindingID, payloadJSON: "{}", nextAttemptAt: .now)
        )

        let result = try await migrationRepo.executeMigration(
            sourceMangaID: srcID,
            targetMangaID: tgtID,
            options: MigrationOptions(mode: .migrate)
        )

        #expect(result.matchedChaptersCount == 3)
        #expect(result.transferredCategoriesCount == 2)
        #expect(result.transferredTrackersCount == 1)

        let updatedSrc = try #require(try await mangaRepo.fetchManga(id: srcID))
        let updatedTgt = try #require(try await mangaRepo.fetchManga(id: tgtID))
        #expect(updatedSrc.isFavorite == false)
        #expect(updatedTgt.isFavorite == true)
        #expect(updatedTgt.readingModeOverride == .webtoon)
        #expect(updatedTgt.dateAdded == oldDate)

        let tgtChapters = try await chapterRepo.fetchChapters(mangaID: tgtID)
        #expect(tgtChapters.first { $0.url == "/n/1" }?.isRead == true)
        #expect(tgtChapters.first { $0.url == "/n/1" }?.lastPageRead == 18)
        #expect(tgtChapters.first { $0.url == "/n/1.5" }?.isBookmarked == true)
        #expect(tgtChapters.first { $0.url == "/n/sp" }?.lastPageRead == 4)
        #expect(tgtChapters.first { $0.url == "/n/2" }?.isRead == false)

        let tgtCategories = try await db.writer.read { dbConn in
            try Int64.fetchAll(dbConn, sql: "SELECT category_id FROM manga_category WHERE manga_id = ?", arguments: [tgtID])
        }
        #expect(tgtCategories.count == 2)

        let tgtBindings = try await trackerRepo.fetchBindings(mangaID: tgtID)
        #expect(tgtBindings.first?.id == bindingID)
        #expect(try await trackerRepo.fetchPendingSyncCount() == 1)

        let historyRows = try await db.writer.read { dbConn in
            try Int.fetchOne(dbConn, sql: "SELECT COUNT(*) FROM reading_history WHERE manga_id = ?", arguments: [tgtID])
        }
        #expect(historyRows == 1)
    }

    @Test("Copy mode keeps both favorited, clones trackers, and honors disabled toggles")
    func executeMigrationCopyAndSelectiveOptions() async throws {
        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let catRepo = GRDBCategoryRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        try await sourceRepo.upsertSource(MangaSource(id: "en.s1", name: "S1", lang: "en"))
        try await sourceRepo.upsertSource(MangaSource(id: "en.s2", name: "S2", lang: "en"))

        let srcID = try #require(try await mangaRepo.upsertManga(Manga(sourceID: "en.s1", url: "/1", title: "One", isFavorite: true)).id)
        let tgtID = try #require(try await mangaRepo.upsertManga(Manga(sourceID: "en.s2", url: "/2", title: "One", isFavorite: false)).id)
        let cat = try await catRepo.createCategory(name: "Action")
        try await catRepo.assignCategories(mangaID: srcID, categoryIDs: [try #require(cat.id)])
        _ = try await trackerRepo.upsertBinding(
            TrackerBinding(mangaID: srcID, serviceID: .myanimelist, remoteMediaID: "99", remoteTitle: "One")
        )

        let result = try await migrationRepo.executeMigration(
            sourceMangaID: srcID,
            targetMangaID: tgtID,
            options: MigrationOptions(
                mode: .copy,
                transferChapters: false,
                transferCategories: false,
                transferTrackers: true,
                transferSettings: false
            )
        )

        #expect(result.transferredCategoriesCount == 0)
        #expect(result.transferredTrackersCount == 1)
        #expect(try await mangaRepo.fetchManga(id: srcID)?.isFavorite == true)
        #expect(try await mangaRepo.fetchManga(id: tgtID)?.isFavorite == true)
        let tgtCopyCategories = try await db.writer.read { dbConn in
            try Int64.fetchAll(dbConn, sql: "SELECT category_id FROM manga_category WHERE manga_id = ?", arguments: [tgtID])
        }
        #expect(tgtCopyCategories.isEmpty)
        // Both source and target retain distinct tracker binding rows.
        #expect(try await trackerRepo.fetchBindings(mangaID: srcID).count == 1)
        #expect(try await trackerRepo.fetchBindings(mangaID: tgtID).count == 1)
    }
}
