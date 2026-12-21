import Foundation

/// Client contract implemented by JS extensions and mock/test providers.
public protocol SourceClient: Sendable {
    var sourceID: String { get }
    func getPopularManga(page: Int) async throws -> MangaPageDTO
    func getLatestUpdates(page: Int) async throws -> MangaPageDTO
    func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO
    func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO
    func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO]
    func getPageList(chapterURL: String) async throws -> [RemotePageDTO]
    func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO
    func getFilterList() async throws -> [FilterDefinition]
}
