import Foundation
import ShioriCore
import ShioriExtensions

/// Errors raised when orchestrating a cross-source manga migration.
public enum MangaMigrationError: Error, Sendable, Equatable, LocalizedError {
    case missingSourceMangaID
    case missingTargetMangaID

    public var errorDescription: String? {
        switch self {
        case .missingSourceMangaID:
            "Source manga does not have a valid database identifier."
        case .missingTargetMangaID:
            "Target manga could not be saved before migrating."
        }
    }
}

/// Coordinates fetching target source details/chapters and atomically transferring library state.
public struct MangaMigrationService: Sendable {
    public let migrationRepository: any MigrationRepository
    public let mangaRepository: any MangaRepository
    public let chapterRepository: any ChapterRepository
    private let clientProvider: @Sendable (String) async throws -> any SourceClient
    private let deleteDownloadsAction: (@Sendable (String, Int64) async throws -> Void)?

    public init(
        migrationRepository: any MigrationRepository,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        clientRegistry: SourceClientRegistry,
        deleteDownloadsAction: (@Sendable (String, Int64) async throws -> Void)? = nil
    ) {
        self.init(
            migrationRepository: migrationRepository,
            mangaRepository: mangaRepository,
            chapterRepository: chapterRepository,
            clientProvider: { sourceID in
                try await clientRegistry.client(for: sourceID)
            },
            deleteDownloadsAction: deleteDownloadsAction
        )
    }

    public init(
        migrationRepository: any MigrationRepository,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        clientProvider: @escaping @Sendable (String) async throws -> any SourceClient,
        deleteDownloadsAction: (@Sendable (String, Int64) async throws -> Void)? = nil
    ) {
        self.migrationRepository = migrationRepository
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.clientProvider = clientProvider
        self.deleteDownloadsAction = deleteDownloadsAction
    }

    public func migrate(
        sourceManga: Manga,
        targetSourceID: String,
        targetDTO: RemoteMangaDTO,
        options: MigrationOptions
    ) async throws -> MigrationResult {
        guard let sourceID = sourceManga.id else {
            throw MangaMigrationError.missingSourceMangaID
        }

        let client = try await clientProvider(targetSourceID)
        let details = (try? await client.getMangaDetails(mangaURL: targetDTO.url)) ?? targetDTO
        let remoteChapters = try await client.getChapterList(mangaURL: targetDTO.url)

        let targetManga = Manga(
            sourceID: targetSourceID,
            url: targetDTO.url,
            title: details.title.isEmpty ? targetDTO.title : details.title,
            altTitles: details.altTitles ?? targetDTO.altTitles ?? [],
            author: details.author ?? targetDTO.author,
            artist: details.artist ?? targetDTO.artist,
            description: details.description ?? targetDTO.description,
            genres: details.genres ?? targetDTO.genres ?? [],
            status: details.status?.domainStatus ?? targetDTO.status?.domainStatus ?? .unknown,
            thumbnailURL: details.thumbnailURL ?? targetDTO.thumbnailURL,
            isFavorite: true,
            lastUpdated: .now,
            lastViewedAt: .now
        )

        let savedTarget = try await mangaRepository.upsertManga(targetManga)
        guard let targetID = savedTarget.id else {
            throw MangaMigrationError.missingTargetMangaID
        }

        _ = try await chapterRepository.mergeRemoteChapters(mangaID: targetID, chapters: remoteChapters)

        var result = try await migrationRepository.executeMigration(
            sourceMangaID: sourceID,
            targetMangaID: targetID,
            options: options
        )

        if options.deleteOldDownloads, let deleteDownloadsAction {
            try? await deleteDownloadsAction(sourceManga.sourceID, sourceID)
            result.deletedOldDownloads = true
        }

        return result
    }
}
