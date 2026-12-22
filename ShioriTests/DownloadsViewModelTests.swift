import Foundation
import ShioriCore
import ShioriDownloads
import ShioriPersistence
import ShioriReader
import Testing
@testable import Shiori

private struct DummyPNGPageSource: PageSource {
    func loadPages() async throws -> [Page] {
        [Page(index: 0, imageURL: "https://vm-test.invalid/0.png")]
    }

    func loadImageData(for page: Page) async throws -> Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])
    }

    func refreshPageList() async throws -> [Page] {
        try await loadPages()
    }
}

private struct DummyPNGPageSourceFactory: PageSourceFactory {
    func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        DummyPNGPageSource()
    }
}

@MainActor
@Suite("DownloadsViewModels")
struct DownloadsViewModelTests {
    @Test("Queue, storage breakdown, reader-lock error, and delete-read workflows")
    func queueStorageAndDetailDownloadFlow() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriDLVM-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let suite = "ShioriDLVM-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settingsStore = UserDefaultsSettingsStore(userDefaults: defaults)
        var settings = settingsStore.loadSettings()
        settings.storageSafetyReserveBytes = 0
        settingsStore.saveSettings(settings)

        let db = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let categoryRepo = GRDBCategoryRepository(databaseManager: db)
        let historyRepo = GRDBHistoryRepository(databaseManager: db)
        let downloadRepo = GRDBDownloadRepository(databaseManager: db)
        let fileStore = DownloadFileStore(rootDirectory: dir)
        let storageGuard = StorageGuard()
        let coordinator = DownloadCoordinator(
            downloadRepository: downloadRepo,
            fileStore: fileStore,
            pageSourceFactory: DummyPNGPageSourceFactory(),
            settingsStore: settingsStore,
            storageGuard: storageGuard,
            networkMonitor: StaticDownloadNetworkMonitor(initialStatus: .wifi),
            retryDelays: [.milliseconds(5)]
        )
        await coordinator.start()

        let manga = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/vm/dl", title: "Offline Tale", isFavorite: true)
        )
        let mID = try #require(manga.id)
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: mID,
            chapters: [
                RemoteChapterDTO(url: "/vm/dl/1", name: "Ch 1", chapterNumber: 1),
                RemoteChapterDTO(url: "/vm/dl/2", name: "Ch 2", chapterNumber: 2)
            ]
        )
        let chapters = try await chapterRepo.fetchChapters(mangaID: mID)
        let ch1 = try #require(chapters[0].id)
        let ch2 = try #require(chapters[1].id)

        let detailVM = MangaDetailViewModel(
            mangaID: mID,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            categoryRepository: categoryRepo,
            historyRepository: historyRepo,
            downloadRepository: downloadRepo,
            downloadCoordinator: coordinator
        )
        detailVM.startObserving()
        try? await Task.sleep(for: .milliseconds(50))

        await detailVM.downloadNextUnread(count: 2)
        for _ in 0..<60 {
            let queue = try await downloadRepo.fetchQueue()
            if queue.count == 2 && queue.allSatisfy({ $0.state == .completed }) {
                break
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        let finalQueue = try await downloadRepo.fetchQueue()
        #expect(finalQueue.allSatisfy { $0.state == .completed })

        let queueVM = DownloadsQueueViewModel(
            downloadRepository: downloadRepo,
            downloadCoordinator: coordinator,
            settingsStore: settingsStore
        )
        queueVM.startObserving()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(queueVM.items.count == 2)
        await queueVM.moveToTop(finalQueue[1])
        let reordered = try await downloadRepo.fetchQueue()
        #expect(reordered[0].chapterID == finalQueue[1].chapterID)

        // Storage view model summarizes downloaded manga.
        let storageVM = DownloadStorageViewModel(
            downloadRepository: downloadRepo,
            downloadCoordinator: coordinator,
            fileStore: fileStore,
            storageGuard: storageGuard,
            settingsStore: settingsStore
        )
        await storageVM.refresh()
        #expect(storageVM.summaries.count == 1)
        #expect(storageVM.totalUsedBytes == 32)

        // Reader lock surfaces error when attempting to delete open chapter.
        await coordinator.markReaderChapterActive(ch1)
        await storageVM.deleteMangaDownloads(storageVM.summaries[0])
        #expect(storageVM.errorMessage != nil)
        storageVM.dismissError()
        await coordinator.markReaderChapterInactive(ch1)

        // Mark ch1 read and delete all read chapters -> leaves ch2.
        try await chapterRepo.setRead(chapterIDs: [ch1], isRead: true)
        await storageVM.deleteAllRead()
        let remaining = try await downloadRepo.fetchDownloadedChapters(mangaID: mID)
        #expect(remaining.count == 1)
        #expect(remaining[0].chapter.id == ch2)

        // Clear remaining download.
        await storageVM.deleteAll()
        #expect(storageVM.summaries.isEmpty)

        queueVM.stopObserving()
        detailVM.stopObserving()
    }
}
