import Foundation
import GRDB
import ShioriCore
import ShioriPersistence
import Testing

@Suite("Tracking Persistence (v4_tracking)")
struct TrackingPersistenceTests {
    @Test func migrationV4IsIdempotentAndCreatesTables() throws {
        let db = try DatabaseManager.makeInMemory()
        try DatabaseManager.makeMigrator().migrate(db.writer)

        let tables = try db.writer.read { db in
            try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        }
        #expect(tables.contains("tracker_account"))
        #expect(tables.contains("tracker_binding"))
        #expect(tables.contains("pending_tracker_sync"))
        #expect(tables.contains("duplicate_ignore"))
    }

    @Test func accountsBindingsQueueUpdatesAndDuplicateMerge() async throws {
        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let categoryRepo = GRDBCategoryRepository(databaseManager: db)

        // Accounts
        try await trackerRepo.upsertAccount(
            TrackerAccount(serviceID: .anilist, username: "shiori_reader")
        )
        #expect(try await trackerRepo.fetchAccount(serviceID: .anilist)?.username == "shiori_reader")

        // Categories + two duplicate manga
        let catA = try await categoryRepo.createCategory(name: "Action")
        let catB = try await categoryRepo.createCategory(name: "Favorites")
        let m1 = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/dup/1", title: "Frieren", isFavorite: true)
        )
        let m2 = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/dup/2", title: "Frieren [Digital]", isFavorite: true)
        )
        let id1 = try #require(m1.id)
        let id2 = try #require(m2.id)
        try await categoryRepo.assignCategories(mangaID: id1, categoryIDs: [try #require(catA.id)])
        try await categoryRepo.assignCategories(mangaID: id2, categoryIDs: [try #require(catB.id)])

        // Chapters: m2 has chapter 1 read + bookmarked at page 9.
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: id1,
            chapters: [RemoteChapterDTO(url: "/c1", name: "Ch 1", chapterNumber: 1.0)]
        )
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: id2,
            chapters: [RemoteChapterDTO(url: "/c1b", name: "Ch 1", chapterNumber: 1.0)]
        )
        let ch2 = try #require(try await chapterRepo.fetchChapters(mangaID: id2).first)
        let ch2ID = try #require(ch2.id)
        try await chapterRepo.updateProgress(chapterID: ch2ID, lastPage: 9, totalPages: 20, isRead: true)
        try await chapterRepo.setBookmarked(chapterIDs: [ch2ID], isBookmarked: true)

        // Binding on secondary only -> must copy to primary on merge.
        let binding = try await trackerRepo.upsertBinding(
            TrackerBinding(
                mangaID: id2,
                serviceID: .myanimelist,
                remoteMediaID: "126287",
                remoteTitle: "Sousou no Frieren",
                status: .reading,
                lastChapterRead: 1
            )
        )
        let bindingID = try #require(binding.id)

        // Pending sync queue
        let queued = try await trackerRepo.enqueuePendingSync(
            PendingTrackerSync(bindingID: bindingID, payloadJSON: "{}", nextAttemptAt: Date().addingTimeInterval(-10))
        )
        #expect(try await trackerRepo.fetchPendingSyncCount() == 1)
        #expect(try await trackerRepo.fetchDuePendingSyncs(now: Date()).count == 1)
        try await trackerRepo.markPendingSyncFailed(id: try #require(queued.id), retryCount: 1, nextAttemptAt: Date().addingTimeInterval(300))
        #expect(try await trackerRepo.fetchDuePendingSyncs(now: Date()).isEmpty)
        try await trackerRepo.deletePendingSync(id: try #require(queued.id))
        #expect(try await trackerRepo.fetchPendingSyncCount() == 0)

        // Duplicate ignore ordering check
        try await trackerRepo.ignoreDuplicatePair(mangaIDA: id2, mangaIDB: id1)
        let ignored = try await trackerRepo.fetchIgnoredDuplicatePairs()
        #expect(ignored.contains("\(min(id1, id2)):\(max(id1, id2))"))

        // Recent updates include favorited chapters.
        let updates = try await trackerRepo.fetchRecentUpdates(limit: 10)
        #expect(updates.count == 2)

        // Transactional merge promotes chapter progress, categories, and bindings.
        try await trackerRepo.mergeDuplicateManga(primaryID: id1, secondaryID: id2)
        let mergedCh = try #require(try await chapterRepo.fetchChapters(mangaID: id1).first)
        #expect(mergedCh.isRead == true)
        #expect(mergedCh.isBookmarked == true)
        #expect(mergedCh.lastPageRead == 9)
        #expect(try await trackerRepo.fetchBindings(mangaID: id1).count == 1)
        #expect(try await mangaRepo.fetchManga(id: id2)?.isFavorite == false)
    }
}
