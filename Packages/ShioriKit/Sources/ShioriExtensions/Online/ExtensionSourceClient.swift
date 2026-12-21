import Foundation
import ShioriCore

/// `SourceClient` decorator applying polite rate limiting, error classification, health tracking, and log persistence.
public struct ExtensionSourceClient: SourceClient, Sendable {
    public let sourceID: String
    private let inner: any SourceClient
    private let rateLimiter: PerSourceRateLimiter
    private let healthTracker: SourceHealthTracker
    private let installedRepository: (any InstalledExtensionRepository)?
    private let baseURL: URL?

    public init(
        inner: any SourceClient,
        rateLimiter: PerSourceRateLimiter,
        healthTracker: SourceHealthTracker,
        installedRepository: (any InstalledExtensionRepository)? = nil,
        baseURL: URL? = nil
    ) {
        self.sourceID = inner.sourceID
        self.inner = inner
        self.rateLimiter = rateLimiter
        self.healthTracker = healthTracker
        self.installedRepository = installedRepository
        self.baseURL = baseURL
    }

    public func getPopularManga(page: Int) async throws -> MangaPageDTO {
        try await execute { try await inner.getPopularManga(page: page) }
    }

    public func getLatestUpdates(page: Int) async throws -> MangaPageDTO {
        try await execute { try await inner.getLatestUpdates(page: page) }
    }

    public func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
        try await execute { try await inner.searchManga(query: query, page: page, filters: filters) }
    }

    public func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO {
        try await execute(urlPath: mangaURL) { try await inner.getMangaDetails(mangaURL: mangaURL) }
    }

    public func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] {
        try await execute(urlPath: mangaURL) { try await inner.getChapterList(mangaURL: mangaURL) }
    }

    public func getPageList(chapterURL: String) async throws -> [RemotePageDTO] {
        try await execute(urlPath: chapterURL) { try await inner.getPageList(chapterURL: chapterURL) }
    }

    public func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
        try await execute { try await inner.getImageRequest(page: page) }
    }

    public func getFilterList() async throws -> [FilterDefinition] {
        try await execute { try await inner.getFilterList() }
    }

    private func execute<T: Sendable>(
        urlPath: String? = nil,
        operation: () async throws -> T
    ) async throws -> T {
        try await rateLimiter.acquire(for: sourceID)
        let requestURL: URL?
        if let urlPath, let baseURL {
            requestURL = URL(string: urlPath, relativeTo: baseURL)?.absoluteURL ?? baseURL
        } else {
            requestURL = baseURL
        }

        do {
            let value = try await operation()
            await healthTracker.recordSuccess(sourceID: sourceID)
            return value
        } catch {
            let classified = SourceErrorClassifier.classify(error, requestURL: requestURL)
            await healthTracker.recordFailure(sourceID: sourceID, error: classified)
            if let installedRepository {
                try? await installedRepository.appendLog(
                    PersistedExtensionLog(
                        extensionID: sourceID,
                        level: "error",
                        message: classified.localizedDescription
                    ),
                    maxRowsPerExtension: 200
                )
            }
            throw classified
        }
    }
}
