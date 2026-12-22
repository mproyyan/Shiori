import Foundation

/// Repository contract backing source listing and atomic manga migration transfers.
public protocol MigrationRepository: Sendable {
    func observeMigrationSources() -> AsyncThrowingStream<[MigrationSourceSummary], Error>
    func fetchMigrationSources() async throws -> [MigrationSourceSummary]
    func observeFavoritedManga(forSourceID sourceID: String) -> AsyncThrowingStream<[LibraryMangaSummary], Error>
    func fetchFavoritedManga(forSourceID sourceID: String) async throws -> [LibraryMangaSummary]
    func executeMigration(
        sourceMangaID: Int64,
        targetMangaID: Int64,
        options: MigrationOptions
    ) async throws -> MigrationResult
}
