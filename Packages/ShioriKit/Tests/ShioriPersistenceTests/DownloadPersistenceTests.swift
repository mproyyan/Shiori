import Foundation
import GRDB
import Testing
@testable import ShioriCore
@testable import ShioriPersistence

@Suite("Download Persistence (v2_downloads)")
struct DownloadPersistenceTests {
    private func seedMangaWithChapters(
        db: DatabaseManager,
        sourceID: String = "fixture",
        url: String = "/m/dl",
        title: String = "Download Manga",
        chapterCount: Int = 3
    ) async throws -> (manga: Manga, chapters: [Chapter]) {
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: sourceID, url: url, title: title, isFavorite: true)
        )
        let mID = try #require(manga.id)
        let dtos = (1...chapterCount).map {
            RemoteChapterDTO(url: "\(url)/c/\($0)", name: "Ch \($0)", chapterNumber: Double($0))
        }
        _ = try await GRDBChapterRepository(databaseManager: db).mergeRemoteChapters(mangaID: mID, chapters: dtos)
        let chapters = try await GRDBChapterRepository(databaseManager: db).fetchChapters(mangaID: mID)
        return (manga, chapters)
    }

    @Test("Enqueues deduplicated chapters, reorders, moves to top/bottom, and skips completed")
    func enqueueReorderAndSkipCompleted() async throws {
        let db = try DatabaseManager.makeInMemory()
        let (_, chapters) = try await seedMangaWithChapters(db: db, chapterCount: 3)
        let c1 = try #require(chapters[0].id)
        let c2 = try #require(chapters[1].id)
        let c3 = try #require(chapters[2].id)
        let repo = GRDBDownloadRepository(databaseManager: db)

        let enqueued = try await repo.enqueue(chapterIDs: [c1, c2, c3, c1])
        #expect(enqueued.count == 3)
        #expect(enqueued.map(\.chapterID) == [c1, c2, c3])
        #expect(enqueued[0].mangaTitle == "Download Manga")
        #expect(enqueued[0].chapterName == "Ch 1")

        try await repo.moveToTop(chapterID: c3)
        var queue = try await repo.fetchQueue()
        #expect(queue.map(\.chapterID) == [c3, c1, c2])

        try await repo.moveToBottom(chapterID: c3)
        queue = try await repo.fetchQueue()
        #expect(queue.map(\.chapterID) == [c1, c2, c3])

        try await repo.reorderQueue(orderedChapterIDs: [c2, c3, c1])
        queue = try await repo.fetchQueue()
        #expect(queue.map(\.chapterID) == [c2, c3, c1])

        // Mark c2 completed -> re-enqueue must skip it.
        try await repo.markChapterCompleted(chapterID: c2, totalPages: 20, bytesDownloaded: 4096)
        let updatedChapters = try await GRDBChapterRepository(databaseManager: db).fetchChapters(mangaID: chapters[0].mangaID)
        let ch2 = try #require(updatedChapters.first { $0.id == c2 })
        #expect(ch2.isDownloaded == true)
        #expect(ch2.downloadBytes == 4096)

        let reEnqueued = try await repo.enqueue(chapterIDs: [c2])
        #expect(reEnqueued.isEmpty)

        // Failed item re-enqueue resets state to queued.
        try await repo.updateState(
            chapterID: c1,
            state: .failed,
            downloadedPages: 2,
            totalPages: 10,
            bytesDownloaded: 200,
            retryCount: 3,
            errorCode: "http_500",
            errorMessage: "Server error"
        )
        _ = try await repo.enqueue(chapterIDs: [c1])
        let reset = try #require(try await repo.fetchItem(chapterID: c1))
        #expect(reset.state == .queued)
        #expect(reset.retryCount == 0)
        #expect(reset.lastErrorCode == nil)
    }

    @Test("Computes storage breakdown, deletes cleanly, and cascades on manga removal")
    func storageBreakdownDeletionAndCascade() async throws {
        let db = try DatabaseManager.makeInMemory()
        let (m1, ch1) = try await seedMangaWithChapters(db: db, url: "/m/a", title: "Alpha", chapterCount: 2)
        let (m2, ch2) = try await seedMangaWithChapters(db: db, url: "/m/b", title: "Beta", chapterCount: 1)
        let repo = GRDBDownloadRepository(databaseManager: db)
        let chRepo = GRDBChapterRepository(databaseManager: db)

        let a1 = try #require(ch1[0].id)
        let a2 = try #require(ch1[1].id)
        let b1 = try #require(ch2[0].id)
        _ = try await repo.enqueue(chapterIDs: [a1, a2, b1])

        try await repo.markChapterCompleted(chapterID: a1, totalPages: 10, bytesDownloaded: 1000)
        try await repo.markChapterCompleted(chapterID: a2, totalPages: 10, bytesDownloaded: 2000)
        try await repo.markChapterCompleted(chapterID: b1, totalPages: 15, bytesDownloaded: 5000)
        try await chRepo.setRead(chapterIDs: [a1], isRead: true)

        let breakdown = try await repo.fetchStorageBreakdown()
        #expect(breakdown.count == 2)
        // Sorted by totalBytes descending.
        #expect(breakdown[0].id == m2.id)
        #expect(breakdown[0].totalBytes == 5000)
        #expect(breakdown[1].id == m1.id)
        #expect(breakdown[1].downloadedChapterCount == 2)
        #expect(breakdown[1].readDownloadedChapterCount == 1)
        #expect(breakdown[1].totalBytes == 3000)

        try await repo.markChaptersDeleted(chapterIDs: [a1])
        let readAfter = try await repo.fetchReadDownloadedChapters()
        #expect(readAfter.isEmpty)

        // Cascade delete on manga removes remaining queue rows.
        let m1ID = try #require(m1.id)
        try await db.writer.write { dbConn in
            try dbConn.execute(sql: "DELETE FROM manga WHERE id = ?", arguments: [m1ID])
        }
        let remainingQueue = try await repo.fetchQueue()
        #expect(remainingQueue.allSatisfy { $0.mangaID != m1ID })
    }

    @Test("v2_downloads migrator is idempotent alongside v3 and v4")
    func migrationIdempotent() throws {
        let db = try DatabaseManager.makeInMemory()
        try DatabaseManager.makeMigrator().migrate(db.writer)
    }
}
