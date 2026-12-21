import Foundation

/// Factory producing the appropriate `PageSource` for a given manga and chapter.
public protocol PageSourceFactory: Sendable {
    func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource
}
