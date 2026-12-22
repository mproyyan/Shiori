import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing
@testable import Shiori

@MainActor
@Suite("UpdatesViewModel and DuplicateFinderViewModel")
struct UpdatesAndDuplicatesViewModelTests {
    @Test("Groups updates by day and scans/ignores/merges duplicates")
    func updatesAndDuplicatesFlow() async throws {
        let db = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let settingsStore = UserDefaultsSettingsStore(userDefaults: UserDefaults(suiteName: "ShioriUpdVM-\(UUID().uuidString)")!)

        let m1 = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/u/1", title: "Alpha Tale", isFavorite: true)
        )
        let m2 = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/u/2", title: "Alpha Tale [Digital]", isFavorite: true)
        )
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: try #require(m1.id),
            chapters: [RemoteChapterDTO(url: "/ch/1", name: "Ch 1", chapterNumber: 1)]
        )

        let updatesVM = UpdatesViewModel(
            trackerRepository: trackerRepo,
            chapterRepository: chapterRepo,
            settingsStore: settingsStore
        )
        updatesVM.startObserving()
        for _ in 0..<20 where updatesVM.entries.isEmpty {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(updatesVM.sections.first?.title == "Today")
        updatesVM.stopObserving()

        let dupVM = DuplicateFinderViewModel(
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            trackerRepository: trackerRepo
        )
        await dupVM.scan()
        #expect(dupVM.candidates.count == 1)

        await dupVM.merge(dupVM.candidates[0], keepPrimaryA: true)
        #expect(dupVM.candidates.isEmpty)
        #expect(try await mangaRepo.fetchManga(id: try #require(m2.id))?.isFavorite == false)
    }
}
