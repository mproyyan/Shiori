import Foundation
import ShioriCore
import ShioriReader
import Testing
@testable import Shiori

private struct StubPageSource: PageSource {
    let pageCount: Int

    func loadPages() async throws -> [Page] {
        (0..<pageCount).map { Page(index: $0, imageURL: "stub://\($0)") }
    }

    func loadImageData(for page: Page) async throws -> Data {
        // Minimal valid PNG signature header for stub unit tests.
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
    }

    func refreshPageList() async throws -> [Page] {
        try await loadPages()
    }
}

private struct StubPageSourceFactory: PageSourceFactory {
    let pageCount: Int
    func makePageSource(for manga: Manga, chapter: Chapter) async throws -> any PageSource {
        StubPageSource(pageCount: pageCount)
    }
}

@MainActor
@Suite("ReaderViewModel")
struct ReaderViewModelTests {
    private func makePipeline() -> PageImagePipeline {
        let dir = FileManager.default.temporaryDirectory.appending(path: "ShioriVMReaderCache-\(UUID().uuidString)")
        return PageImagePipeline(memoryLimitBytes: 8 * 1024 * 1024, diskCache: DiskLRUCache(directoryURL: dir, maxBytes: 1024 * 1024))
    }

    @Test("Resumes partially read chapter at lastPageRead and starts completed chapter at 0")
    func resumeBehavior() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        let historyRepo = InMemoryHistoryRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Resume Series"))
        await chapterRepo.seed([
            Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, isRead: false, lastPageRead: 4, totalPages: 10),
            Chapter(id: 20, mangaID: 1, url: "/1/2", name: "Ch 2", chapterNumber: 2, sourceOrder: 1, isRead: true, lastPageRead: 9, totalPages: 10)
        ])

        let partialVM = ReaderViewModel(
            mangaID: 1, chapterID: 10,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: historyRepo,
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 10),
            pageImagePipeline: makePipeline()
        )
        await partialVM.loadInitialChapter()
        #expect(partialVM.currentPageIndex == 4)

        let readVM = ReaderViewModel(
            mangaID: 1, chapterID: 20,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: historyRepo,
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 10),
            pageImagePipeline: makePipeline()
        )
        await readVM.loadInitialChapter()
        #expect(readVM.currentPageIndex == 0)
    }

    @Test("Marks chapter read on last page and >= 95% Webtoon scroll progress")
    func autoMarkReadAndFlush() async throws {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        let historyRepo = InMemoryHistoryRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Auto Read"))
        await chapterRepo.seed([
            Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, totalPages: 5)
        ])

        let vm = ReaderViewModel(
            mangaID: 1, chapterID: 10,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: historyRepo,
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 5),
            pageImagePipeline: makePipeline()
        )
        await vm.loadInitialChapter()
        vm.pageDidChange(to: 4)
        await vm.flushProgress()

        let saved = await chapterRepo.items[10]
        #expect(saved?.isRead == true)
        #expect(saved?.lastPageRead == 4)
        #expect(await historyRepo.recordedChapterIDs.contains(10))

        // Verify Webtoon >= 95% threshold also marks read.
        try await mangaRepo.updateReadingMode(mangaID: 1, mode: .webtoon)
        await chapterRepo.seed([
            Chapter(id: 11, mangaID: 1, url: "/1/2", name: "Ch 2", chapterNumber: 2, sourceOrder: 1, totalPages: 10)
        ])
        let webtoonVM = ReaderViewModel(
            mangaID: 1, chapterID: 11,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: historyRepo,
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 10),
            pageImagePipeline: makePipeline()
        )
        await webtoonVM.loadInitialChapter()
        webtoonVM.scrollProgressDidChange(0.96)
        await webtoonVM.flushProgress()
        #expect(await chapterRepo.items[11]?.isRead == true)
    }

    @Test("RTL tap zones flip navigation and center tap toggles HUD")
    func rtlTapZonesAndHUD() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "RTL Series", readingModeOverride: .rightToLeft))
        await chapterRepo.seed([
            Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, totalPages: 6)
        ])

        let vm = ReaderViewModel(
            mangaID: 1, chapterID: 10,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: InMemoryHistoryRepository(),
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 6),
            pageImagePipeline: makePipeline()
        )
        await vm.loadInitialChapter()
        #expect(vm.currentPageIndex == 0)

        // Left tap advances in RTL mode.
        vm.handleTap(normalizedX: 0.1, normalizedY: 0.5)
        #expect(vm.currentPageIndex == 1)

        // Right tap goes back in RTL mode.
        vm.handleTap(normalizedX: 0.9, normalizedY: 0.5)
        #expect(vm.currentPageIndex == 0)

        // Center tap toggles HUD.
        #expect(vm.isHUDVisible == false)
        vm.handleTap(normalizedX: 0.5, normalizedY: 0.5)
        #expect(vm.isHUDVisible == true)
    }

    @Test("Transitions to next/previous chapters and detects skipped gap warnings")
    func chapterTransitionsAndGap() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Transitions"))
        await chapterRepo.seed([
            Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, totalPages: 5),
            Chapter(id: 30, mangaID: 1, url: "/1/3", name: "Ch 3", chapterNumber: 3, sourceOrder: 1, totalPages: 5)
        ])

        let vm = ReaderViewModel(
            mangaID: 1, chapterID: 10,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: InMemoryHistoryRepository(),
            settingsStore: InMemorySettingsStore(), pageSourceFactory: StubPageSourceFactory(pageCount: 5),
            pageImagePipeline: makePipeline()
        )
        await vm.loadInitialChapter()
        #expect(vm.nextTransition?.missingChapterWarning == "Jump: Ch. 1 → Ch. 3")

        await vm.goToNextChapter()
        #expect(vm.currentChapter?.id == 30)
        #expect(vm.currentPageIndex == 0)

        await vm.goToPreviousChapter()
        #expect(vm.currentChapter?.id == 10)
    }

    @Test("Per-manga override does not overwrite global default reading mode")
    func perMangaVsGlobalSettings() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        let settingsStore = InMemorySettingsStore()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Settings"))
        await chapterRepo.seed([
            Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, totalPages: 5)
        ])

        let vm = ReaderViewModel(
            mangaID: 1, chapterID: 10,
            mangaRepository: mangaRepo, chapterRepository: chapterRepo, historyRepository: InMemoryHistoryRepository(),
            settingsStore: settingsStore, pageSourceFactory: StubPageSourceFactory(pageCount: 5),
            pageImagePipeline: makePipeline()
        )
        await vm.loadInitialChapter()
        await vm.setPerMangaReadingMode(.webtoon)

        #expect(vm.effectiveReadingMode == .webtoon)
        #expect(settingsStore.loadSettings().readerSettings.readingMode == .rightToLeft)
        #expect(await mangaRepo.items[1]?.readingModeOverride == .webtoon)

        var updated = vm.settings
        updated.extraDimAmount = 0.45
        vm.updateGlobalSettings(updated)
        #expect(settingsStore.loadSettings().readerSettings.extraDimAmount == 0.45)
    }
}
