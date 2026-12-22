import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing
@testable import Shiori

private struct FakeMigrateSourceClient: SourceClient {
    let sourceID: String
    let shouldFailSearch: Bool

    func getPopularManga(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
    func getLatestUpdates(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
    func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
        if shouldFailSearch {
            throw SourceError.offline
        }
        return .init(
            entries: [
                RemoteMangaDTO(url: "/\(sourceID)/match", title: "\(query) (\(sourceID))")
            ],
            hasNextPage: false
        )
    }
    func getFilterList() async throws -> [FilterDefinition] { [] }
    func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO {
        RemoteMangaDTO(url: mangaURL, title: "Migrated Target")
    }
    func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] {
        [RemoteChapterDTO(url: "\(mangaURL)/1", name: "Ch 1", chapterNumber: 1.0)]
    }
    func getPageList(chapterURL: String) async throws -> [RemotePageDTO] { [] }
    func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
        .init(url: page.imageURL ?? "", headers: [:])
    }
}

@MainActor
@Suite("MigrateViewModels")
struct MigrateViewModelTests {
    @Test("Groups unmapped sources, searches all extensions, and executes migration")
    func fullMigrateViewModelFlow() async throws {
        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        try await sourceRepo.upsertSource(MangaSource(id: "mihon.555", name: "Mihon Old", lang: "en", isEnabled: false))
        try await sourceRepo.upsertSource(MangaSource(id: "en.good", name: "Good Ext", lang: "en", isEnabled: true))
        try await sourceRepo.upsertSource(MangaSource(id: "en.down", name: "Down Ext", lang: "en", isEnabled: true))

        let srcManga = try await mangaRepo.upsertManga(
            Manga(sourceID: "mihon.555", url: "/old/1", title: "Lantern", isFavorite: true)
        )
        let srcID = try #require(srcManga.id)
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: srcID,
            chapters: [RemoteChapterDTO(url: "/old/1/1", name: "Ch 1", chapterNumber: 1.0)]
        )
        let srcCh1 = try #require(try await chapterRepo.fetchChapters(mangaID: srcID).first?.id)
        try await chapterRepo.updateProgress(chapterID: srcCh1, lastPage: 5, totalPages: 10, isRead: true)

        // 1. MigrateSourcesViewModel groups unmapped first.
        let sourcesVM = MigrateSourcesViewModel(migrationRepository: migrationRepo)
        sourcesVM.startObserving()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(sourcesVM.unmappedSources.map(\.id) == ["mihon.555"])
        #expect(sourcesVM.mappedSources.isEmpty)
        sourcesVM.stopObserving()

        // 2. MigrateSourceMangaViewModel loads manga for source.
        let sourceMangaVM = MigrateSourceMangaViewModel(
            sourceID: "mihon.555",
            migrationRepository: migrationRepo,
            sourceRepository: sourceRepo
        )
        sourceMangaVM.startObserving()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(sourceMangaVM.sourceName == "Mihon Old")
        #expect(sourceMangaVM.mangaItems.map(\.title) == ["Lantern"])
        sourceMangaVM.stopObserving()

        // 3. MigrateSearchViewModel searches all extensions and isolates failures.
        let clients: [String: any SourceClient] = [
            "en.good": FakeMigrateSourceClient(sourceID: "en.good", shouldFailSearch: false),
            "en.down": FakeMigrateSourceClient(sourceID: "en.down", shouldFailSearch: true)
        ]
        let service = MangaMigrationService(
            migrationRepository: migrationRepo,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            clientProvider: { id in
                guard let client = clients[id] else { throw SourceError.sourceDisabled(sourceID: id) }
                return client
            }
        )
        let searchVM = MigrateSearchViewModel(
            sourceMangaID: srcID,
            mangaRepository: mangaRepo,
            sourceRepository: sourceRepo,
            clientProvider: { id in
                guard let client = clients[id] else { throw SourceError.sourceDisabled(sourceID: id) }
                return client
            },
            migrationService: service
        )
        await searchVM.loadAndSearch()
        for _ in 0..<40 {
            if !searchVM.isSearching { break }
            try? await Task.sleep(for: .milliseconds(25))
        }

        guard case .results(let goodEntries) = searchVM.rowStates["en.good"] else {
            Issue.record("Expected results for en.good")
            return
        }
        guard case .failed = searchVM.rowStates["en.down"] else {
            Issue.record("Expected failure isolation for en.down")
            return
        }

        let goodSource = try #require(try await sourceRepo.fetchSource(id: "en.good"))
        searchVM.selectTarget(source: goodSource, dto: goodEntries[0])
        #expect(searchVM.pendingTarget != nil)

        await searchVM.confirmMigration(mode: .migrate)
        #expect(searchVM.pendingTarget == nil)
        let result = try #require(searchVM.completedResult)
        #expect(result.targetSourceID == "en.good")
        #expect(result.matchedChaptersCount == 1)
        #expect(try await mangaRepo.fetchManga(id: srcID)?.isFavorite == false)
    }

    @Test("Preserves exact challenged search URL and recovers on retry")
    func preservesChallengeURLAndRetries() async throws {
        let challengedURL = URL(string: "https://comick.live/api/search?q=Lantern")!

        final class ChallengeOnceClient: SourceClient, @unchecked Sendable {
            let sourceID = "en.cf"
            let challengedURL: URL
            private let lock = NSLock()
            private var attempts = 0

            init(challengedURL: URL) { self.challengedURL = challengedURL }

            func getPopularManga(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
            func getLatestUpdates(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
            private func nextAttempt() -> Int {
                lock.lock()
                defer { lock.unlock() }
                attempts += 1
                return attempts
            }

            func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
                if nextAttempt() == 1 {
                    throw SourceError.challengeRequired(url: challengedURL)
                }
                return .init(
                    entries: [RemoteMangaDTO(url: "/cf/match", title: "\(query) Match")],
                    hasNextPage: false
                )
            }
            func getFilterList() async throws -> [FilterDefinition] { [] }
            func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO { .init(url: mangaURL, title: "Match") }
            func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] { [] }
            func getPageList(chapterURL: String) async throws -> [RemotePageDTO] { [] }
            func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO { .init(url: "", headers: [:]) }
        }

        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let migrationRepo = GRDBMigrationRepository(databaseManager: db)

        try await sourceRepo.upsertSource(MangaSource(id: "mihon.555", name: "Mihon Old", lang: "en", isEnabled: false))
        try await sourceRepo.upsertSource(MangaSource(id: "en.cf", name: "CF Source", lang: "en", baseURL: "https://comick.live", isEnabled: true))
        let srcManga = try await mangaRepo.upsertManga(
            Manga(sourceID: "mihon.555", url: "/old/cf", title: "Lantern", isFavorite: true)
        )
        let srcID = try #require(srcManga.id)
        let client = ChallengeOnceClient(challengedURL: challengedURL)

        let service = MangaMigrationService(
            migrationRepository: migrationRepo,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            clientProvider: { _ in client }
        )
        let searchVM = MigrateSearchViewModel(
            sourceMangaID: srcID,
            mangaRepository: mangaRepo,
            sourceRepository: sourceRepo,
            clientProvider: { _ in client },
            migrationService: service
        )

        await searchVM.loadAndSearch()
        for _ in 0..<40 {
            if !searchVM.isSearching { break }
            try? await Task.sleep(for: .milliseconds(25))
        }

        guard case .failed(.challengeRequired(let url)) = searchVM.rowStates["en.cf"] else {
            Issue.record("Expected challengeRequired failure for en.cf")
            return
        }
        #expect(url == challengedURL)

        await searchVM.retry(sourceID: "en.cf")
        guard case .results(let entries) = searchVM.rowStates["en.cf"] else {
            Issue.record("Expected results after retry for en.cf")
            return
        }
        #expect(entries.first?.title == "Lantern Match")
    }
}
