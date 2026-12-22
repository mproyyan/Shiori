import Foundation

/// Repository contract backing the persistent download queue and offline storage breakdown.
public protocol DownloadRepository: Sendable {
    func observeQueue() -> AsyncThrowingStream<[DownloadQueueItem], Error>
    func observeActiveCount() -> AsyncThrowingStream<Int, Error>
    func observeQueueForManga(mangaID: Int64) -> AsyncThrowingStream<[DownloadQueueItem], Error>
    func fetchQueue() async throws -> [DownloadQueueItem]
    func fetchItem(chapterID: Int64) async throws -> DownloadQueueItem?
    func enqueue(chapterIDs: [Int64]) async throws -> [DownloadQueueItem]
    func updateState(
        chapterID: Int64,
        state: DownloadState,
        downloadedPages: Int?,
        totalPages: Int?,
        bytesDownloaded: Int64?,
        retryCount: Int?,
        errorCode: String?,
        errorMessage: String?
    ) async throws
    func markChapterCompleted(chapterID: Int64, totalPages: Int, bytesDownloaded: Int64) async throws
    func markChaptersDeleted(chapterIDs: [Int64]) async throws
    func removeFromQueue(chapterIDs: [Int64]) async throws
    func clearCompleted() async throws
    func reorderQueue(orderedChapterIDs: [Int64]) async throws
    func moveToTop(chapterID: Int64) async throws
    func moveToBottom(chapterID: Int64) async throws
    func transitionStates(from states: [DownloadState], to target: DownloadState) async throws -> Int
    func fetchStorageBreakdown() async throws -> [MangaStorageSummary]
    func fetchDownloadedChapters(mangaID: Int64?) async throws -> [(manga: Manga, chapter: Chapter)]
    func fetchReadDownloadedChapters() async throws -> [(manga: Manga, chapter: Chapter)]
    func fetchChapterContext(chapterID: Int64) async throws -> (manga: Manga, chapter: Chapter)?
}
