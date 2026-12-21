import Foundation

/// Repository contract for managing chapter metadata and reading progress.
public protocol ChapterRepository: Sendable {
    func observeChapters(mangaID: Int64, filter: ChapterFilter, sort: ChapterSort) -> AsyncThrowingStream<[Chapter], Error>
    func fetchChapters(mangaID: Int64) async throws -> [Chapter]
    func mergeRemoteChapters(mangaID: Int64, chapters: [RemoteChapterDTO]) async throws -> ChapterMergeResult
    func updateProgress(chapterID: Int64, lastPage: Int, totalPages: Int?, isRead: Bool) async throws
    func setRead(chapterIDs: [Int64], isRead: Bool) async throws
    func setBookmarked(chapterIDs: [Int64], isBookmarked: Bool) async throws
}
