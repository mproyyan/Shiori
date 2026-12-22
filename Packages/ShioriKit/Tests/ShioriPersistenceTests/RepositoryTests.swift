import Foundation
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("GRDB Repositories & FixtureImporter")
struct RepositoryTests {
    @Test("Unfavoriting retains chapters and history; re-favoriting restores them")
    func favoriteTogglePreservesData() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)
        let chapterRepo = GRDBChapterRepository(databaseManager: manager)
        let historyRepo = GRDBHistoryRepository(databaseManager: manager)

        let saved = try await mangaRepo.upsertManga(Manga(sourceID: "fixture", url: "/fav", title: "Fav Series", isFavorite: true))
        let mangaID = try #require(saved.id)
        _ = try await chapterRepo.mergeRemoteChapters(mangaID: mangaID, chapters: [
            RemoteChapterDTO(url: "/fav/1", name: "Ch 1", chapterNumber: 1)
        ])

        var firstBatch: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending) {
            firstBatch = batch
            break
        }
        let chapterID = try #require(firstBatch.first?.id)
        try await chapterRepo.updateProgress(chapterID: chapterID, lastPage: 15, totalPages: 20, isRead: false)
        try await historyRepo.recordRead(mangaID: mangaID, chapterID: chapterID, at: .now)

        try await mangaRepo.setFavorite(mangaID: mangaID, isFavorite: false, categoryIDs: nil)
        var libraryWhenOff: [LibraryMangaSummary] = []
        for try await batch in mangaRepo.observeLibrary(query: LibraryQuery()) {
            libraryWhenOff = batch
            break
        }
        #expect(libraryWhenOff.isEmpty)

        try await mangaRepo.setFavorite(mangaID: mangaID, isFavorite: true, categoryIDs: nil)
        var restoredChapters: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending) {
            restoredChapters = batch
            break
        }
        #expect(restoredChapters.first?.lastPageRead == 15)
    }

    @Test("Category CRUD validates empty and case-insensitive duplicates and preserves manga on delete")
    func categoryCRUDAndValidation() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let catRepo = GRDBCategoryRepository(databaseManager: manager)
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)

        await #expect(throws: CategoryError.emptyName) {
            _ = try await catRepo.createCategory(name: "   ")
        }

        let reading = try await catRepo.createCategory(name: "Reading")
        let completed = try await catRepo.createCategory(name: "Completed")
        let readingID = try #require(reading.id)
        let completedID = try #require(completed.id)

        await #expect(throws: CategoryError.duplicateName("reading")) {
            _ = try await catRepo.createCategory(name: "reading")
        }

        try await catRepo.renameCategory(id: completedID, name: "Finished")
        try await catRepo.reorderCategories(orderedIDs: [completedID, readingID])

        var categories: [ShioriCore.Category] = []
        for try await batch in catRepo.observeCategories() {
            categories = batch
            break
        }
        #expect(categories.map(\.name) == ["Finished", "Reading"])

        let manga = try await mangaRepo.upsertManga(Manga(sourceID: "fixture", url: "/cat", title: "Cat Test", isFavorite: true))
        let mangaID = try #require(manga.id)
        try await catRepo.assignCategories(mangaID: mangaID, categoryIDs: [readingID])
        try await catRepo.deleteCategory(id: readingID)

        #expect(try await mangaRepo.fetchManga(id: mangaID) != nil)
    }

    @Test("Chapter merge preserves read, bookmark, progress, and download flags")
    func chapterMergePreservesUserState() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)
        let chapterRepo = GRDBChapterRepository(databaseManager: manager)

        let manga = try await mangaRepo.upsertManga(Manga(sourceID: "fixture", url: "/merge", title: "Merge Test"))
        let mangaID = try #require(manga.id)

        let first = try await chapterRepo.mergeRemoteChapters(mangaID: mangaID, chapters: [
            RemoteChapterDTO(url: "/merge/1", name: "Ch 1", chapterNumber: 1),
            RemoteChapterDTO(url: "/merge/2", name: "Ch 2", chapterNumber: 2)
        ])
        #expect(first == ChapterMergeResult(insertedCount: 2, updatedCount: 0, retainedMissingCount: 0))

        var chapters: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending) {
            chapters = batch
            break
        }
        let ch1ID = try #require(chapters.first?.id)
        try await chapterRepo.updateProgress(chapterID: ch1ID, lastPage: 22, totalPages: 22, isRead: true)
        try await chapterRepo.setBookmarked(chapterIDs: [ch1ID], isBookmarked: true)

        let second = try await chapterRepo.mergeRemoteChapters(mangaID: mangaID, chapters: [
            RemoteChapterDTO(url: "/merge/1", name: "Ch 1 (Updated)", chapterNumber: 1),
            RemoteChapterDTO(url: "/merge/3", name: "Ch 3", chapterNumber: 3)
        ])
        #expect(second == ChapterMergeResult(insertedCount: 1, updatedCount: 1, retainedMissingCount: 1))

        var merged: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending) {
            merged = batch
            break
        }
        let updatedCh1 = try #require(merged.first(where: { $0.url == "/merge/1" }))
        #expect(updatedCh1.name == "Ch 1 (Updated)")
        #expect(updatedCh1.isRead == true)
        #expect(updatedCh1.isBookmarked == true)
        #expect(updatedCh1.lastPageRead == 22)
    }

    @Test("FixtureImporter seeds sample library and PNG covers idempotently")
    func fixtureImporterIdempotency() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "ShioriFixtureTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let importer = FixtureImporter(databaseManager: manager, fixturesDirectory: tempDir)
        let firstCount = try await importer.importSampleLibrary()
        let secondCount = try await importer.importSampleLibrary()

        #expect(firstCount == 6)
        #expect(secondCount == 0)

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        #expect(files.filter { $0.pathExtension == "png" }.count == 6)
    }

    @Test("Library summary chapter counts are not multiplied by multiple reading history rows")
    func librarySummaryCountsNotMultipliedByReadingHistory() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)
        let chapterRepo = GRDBChapterRepository(databaseManager: manager)
        let historyRepo = GRDBHistoryRepository(databaseManager: manager)

        let mangaA = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/multi-hist/a", title: "Alpha", isFavorite: true)
        )
        let mangaAID = try #require(mangaA.id)

        let mangaB = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/multi-hist/b", title: "Beta", isFavorite: true)
        )
        let mangaBID = try #require(mangaB.id)

        let remoteChaptersA = (1...10).map { num in
            RemoteChapterDTO(url: "/multi-hist/a/\(num)", name: "Ch \(num)", chapterNumber: Double(num))
        }
        _ = try await chapterRepo.mergeRemoteChapters(mangaID: mangaAID, chapters: remoteChaptersA)

        _ = try await chapterRepo.mergeRemoteChapters(mangaID: mangaBID, chapters: [
            RemoteChapterDTO(url: "/multi-hist/b/1", name: "Ch 1", chapterNumber: 1)
        ])

        var chaptersA: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(
            mangaID: mangaAID,
            filter: ChapterFilter(),
            sort: .chapterNumberAscending
        ) {
            chaptersA = batch
            break
        }
        #expect(chaptersA.count == 10)

        let t1 = Date(timeIntervalSince1970: 1_700_000_100)
        let t2 = Date(timeIntervalSince1970: 1_700_000_200)
        let t3 = Date(timeIntervalSince1970: 1_700_000_300)
        let readTimestamps = [t1, t2, t3]

        for (index, timestamp) in readTimestamps.enumerated() {
            let chapterID = try #require(chaptersA[index].id)
            try await chapterRepo.updateProgress(chapterID: chapterID, lastPage: 10, totalPages: 10, isRead: true)
            try await historyRepo.recordRead(mangaID: mangaAID, chapterID: chapterID, at: timestamp)
        }

        // Mark 2 chapters downloaded and 1 chapter bookmarked on Manga A.
        let downloadedIDs = [try #require(chaptersA[0].id), try #require(chaptersA[3].id)]
        try await manager.writer.write { db in
            for id in downloadedIDs {
                try db.execute(
                    sql: "UPDATE chapter SET is_downloaded = 1 WHERE id = ?",
                    arguments: [id]
                )
            }
        }
        try await chapterRepo.setBookmarked(chapterIDs: [try #require(chaptersA[4].id)], isBookmarked: true)

        // Record an older read on Manga B so lastRead sorting is verified.
        var chaptersB: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(
            mangaID: mangaBID,
            filter: ChapterFilter(),
            sort: .chapterNumberAscending
        ) {
            chaptersB = batch
            break
        }
        let olderTime = Date(timeIntervalSince1970: 1_700_000_050)
        try await historyRepo.recordRead(mangaID: mangaBID, chapterID: try #require(chaptersB[0].id), at: olderTime)

        let all = try await manager.writer.read { db in
            try GRDBMangaRepository.fetchLibrarySummaries(
                in: db,
                query: LibraryQuery(sortOption: .lastRead, sortDirection: .descending)
            )
        }
        #expect(all.map(\.id) == [mangaAID, mangaBID])
        let summaryA = try #require(all.first)
        #expect(summaryA.totalChapters == 10)
        #expect(summaryA.unreadCount == 7)
        #expect(summaryA.downloadedCount == 2)
        #expect(summaryA.lastReadAt == t3)

        let filtered = try await manager.writer.read { db in
            try GRDBMangaRepository.fetchLibrarySummaries(
                in: db,
                query: LibraryQuery(filters: [.unread, .started, .hasBookmarks, .downloadedOnly])
            )
        }
        #expect(filtered.map(\.id) == [mangaAID])
        #expect(filtered.first?.totalChapters == 10)
        #expect(filtered.first?.unreadCount == 7)
        #expect(filtered.first?.downloadedCount == 2)
    }

    @Test("Deleting a category detaches it without removing manga, and unfavoriting detaches all categories")
    func categoryDeletionAndUnfavoriteDetachCategories() async throws {
        let manager = try DatabaseManager.makeInMemory()
        let catRepo = GRDBCategoryRepository(databaseManager: manager)
        let mangaRepo = GRDBMangaRepository(databaseManager: manager)
        let chapterRepo = GRDBChapterRepository(databaseManager: manager)
        let historyRepo = GRDBHistoryRepository(databaseManager: manager)

        let reading = try await catRepo.createCategory(name: "Reading")
        let action = try await catRepo.createCategory(name: "Action")
        let readingID = try #require(reading.id)
        let actionID = try #require(action.id)

        let manga = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/detach", title: "Detach Test", isFavorite: true)
        )
        let mangaID = try #require(manga.id)
        _ = try await chapterRepo.mergeRemoteChapters(mangaID: mangaID, chapters: [
            RemoteChapterDTO(url: "/detach/1", name: "Ch 1", chapterNumber: 1)
        ])
        let ch1ID = try #require(try await chapterRepo.fetchChapters(mangaID: mangaID).first?.id)
        try await chapterRepo.updateProgress(chapterID: ch1ID, lastPage: 5, totalPages: 12, isRead: false)
        try await historyRepo.recordRead(mangaID: mangaID, chapterID: ch1ID, at: .now)

        try await catRepo.assignCategories(mangaID: mangaID, categoryIDs: [readingID, actionID])

        // 1. Delete Reading category -> detaches only Reading; manga stays favorited and attached to Action.
        try await catRepo.deleteCategory(id: readingID)
        #expect(try await mangaRepo.fetchManga(id: mangaID)?.isFavorite == true)

        var remainingIDs: Set<Int64> = []
        for try await batch in catRepo.observeCategoryIDs(forMangaID: mangaID) {
            remainingIDs = batch
            break
        }
        #expect(remainingIDs == [actionID])

        // 2. Remove manga from library -> detaches all remaining categories while retaining chapters & progress.
        try await mangaRepo.setFavorite(mangaID: mangaID, isFavorite: false, categoryIDs: nil)
        #expect(try await mangaRepo.fetchManga(id: mangaID)?.isFavorite == false)

        var afterUnfavoriteIDs: Set<Int64> = [actionID]
        for try await batch in catRepo.observeCategoryIDs(forMangaID: mangaID) {
            afterUnfavoriteIDs = batch
            break
        }
        #expect(afterUnfavoriteIDs.isEmpty)

        let chapters = try await chapterRepo.fetchChapters(mangaID: mangaID)
        #expect(chapters.first?.lastPageRead == 5)
    }
}
