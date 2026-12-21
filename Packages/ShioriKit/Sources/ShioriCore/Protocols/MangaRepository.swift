import Foundation

/// Repository contract for managing library manga records.
public protocol MangaRepository: Sendable {
    func observeLibrary(query: LibraryQuery) -> AsyncThrowingStream<[LibraryMangaSummary], Error>
    func observeManga(id: Int64) -> AsyncThrowingStream<Manga?, Error>
    func fetchManga(id: Int64) async throws -> Manga?
    func upsertManga(_ manga: Manga) async throws -> Manga
    func setFavorite(mangaID: Int64, isFavorite: Bool, categoryIDs: [Int64]?) async throws
    func updateReadingMode(mangaID: Int64, mode: ReadingMode?) async throws
}
