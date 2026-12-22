import Foundation
import ShioriCore

/// Prefers verified on-disk downloaded chapters before delegating to the online/local fallback factory.
public struct OfflineFirstPageSourceFactory: PageSourceFactory, Sendable {
    private let fallbackFactory: any PageSourceFactory
    private let fileStore: DownloadFileStore

    public init(fallbackFactory: any PageSourceFactory, fileStore: DownloadFileStore) {
        self.fallbackFactory = fallbackFactory
        self.fileStore = fileStore
    }

    public func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        if let chapterID = chapter.id,
           let dir = fileStore.committedDirectoryIfValid(
               sourceID: manga.sourceID,
               mangaID: chapter.mangaID,
               chapterID: chapterID
           ) {
            return DownloadedPageSource(chapterDirectory: dir, fileStore: fileStore)
        }
        return try await fallbackFactory.makePageSource(for: manga, chapter: chapter)
    }
}
