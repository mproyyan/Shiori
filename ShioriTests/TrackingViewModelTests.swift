import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing
@testable import Shiori

private struct FakeTrackerClient: TrackerClient {
    let serviceID: TrackerServiceID = .anilist

    func fetchCurrentUser() async throws -> TrackerAccount {
        TrackerAccount(serviceID: .anilist, username: "DemoUser")
    }

    func search(query: String) async throws -> [TrackerSearchResult] {
        [TrackerSearchResult(serviceID: .anilist, remoteMediaID: "555", title: query, totalChapters: 50)]
    }

    func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        TrackerRemoteEntry(serviceID: .anilist, remoteMediaID: remoteMediaID, status: .reading, lastChapterRead: 10, totalChapters: 50, score: 8)
    }

    func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        TrackerRemoteEntry(serviceID: .anilist, remoteMediaID: update.remoteMediaID, status: update.status, lastChapterRead: update.lastChapterRead, score: update.score)
    }

    func refreshTokenIfNeeded() async throws {}
}

@MainActor
@Suite("TrackingViewModels")
struct TrackingViewModelTests {
    @Test("Connects tracker, searches, binds, and resolves conflict")
    func connectBindAndConflict() async throws {
        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let settingsStore = UserDefaultsSettingsStore(userDefaults: UserDefaults(suiteName: "ShioriTrackVM-\(UUID().uuidString)")!)
        let tokenStore = InMemoryTrackerTokenStore()
        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.anilist: FakeTrackerClient()],
            conflictPolicyProvider: { .alwaysAsk }
        )

        _ = try await coordinator.connectAccount(serviceID: .anilist, token: OAuthToken(accessToken: "demo"))
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/t/1", title: "Tracked Manga", isFavorite: true)
        )
        let mangaID = try #require(manga.id)

        let sheetVM = TrackingSheetViewModel(
            mangaID: mangaID,
            mangaTitle: "Tracked Manga",
            trackerRepository: trackerRepo,
            coordinator: coordinator
        )
        await sheetVM.load()
        #expect(sheetVM.accounts.count == 1)

        await sheetVM.search(service: .anilist)
        #expect(sheetVM.searchResults.count == 1)

        await sheetVM.bind(sheetVM.searchResults[0])
        var binding = try #require(sheetVM.binding(for: .anilist))
        #expect(binding.lastChapterRead == 10)

        // Mutate local chapter to 4 and pull remote (10) -> conflict under .alwaysAsk.
        binding.lastChapterRead = 4
        binding = try await trackerRepo.upsertBinding(binding)
        await sheetVM.pullSync(binding)
        #expect(sheetVM.pendingConflict != nil)

        await sheetVM.resolveConflict(useRemote: true)
        #expect(sheetVM.binding(for: .anilist)?.lastChapterRead == 10)
        #expect(sheetVM.pendingConflict == nil)
    }
}
