import Foundation
import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("MangaDetailViewModel")
struct MangaDetailViewModelTests {
    @Test("Computes resumeChapter and primary CTA title accurately")
    func resumeChapterAndCTA() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Test", isFavorite: false))
        await chapterRepo.seed([
            Chapter(id: 1, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0, isRead: true),
            Chapter(id: 2, mangaID: 1, url: "/1/2", name: "Ch 2", chapterNumber: 2, sourceOrder: 1, isRead: false, lastPageRead: 5),
            Chapter(id: 3, mangaID: 1, url: "/1/3", name: "Ch 3", chapterNumber: 3, sourceOrder: 2, isRead: false)
        ])

        let vm = MangaDetailViewModel(
            mangaID: 1,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            categoryRepository: InMemoryCategoryRepository(),
            historyRepository: InMemoryHistoryRepository()
        )
        vm.startObserving()
        try? await Task.sleep(for: .milliseconds(50))

        #expect(vm.resumeChapter?.id == 2)
        #expect(vm.primaryCTATitle == "Continue Ch. 2")
        vm.stopObserving()
    }

    @Test("Marks previous chapters as read and records reading history on open")
    func markPreviousAndRecordHistory() async {
        let mangaRepo = InMemoryMangaRepository()
        let chapterRepo = InMemoryChapterRepository()
        let historyRepo = InMemoryHistoryRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Test", isFavorite: true))

        let ch1 = Chapter(id: 10, mangaID: 1, url: "/1/1", name: "Ch 1", chapterNumber: 1, sourceOrder: 0)
        let ch2 = Chapter(id: 20, mangaID: 1, url: "/1/2", name: "Ch 2", chapterNumber: 2, sourceOrder: 1)
        let ch3 = Chapter(id: 30, mangaID: 1, url: "/1/3", name: "Ch 3", chapterNumber: 3, sourceOrder: 2)
        await chapterRepo.seed([ch1, ch2, ch3])

        let vm = MangaDetailViewModel(
            mangaID: 1,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            categoryRepository: InMemoryCategoryRepository(),
            historyRepository: historyRepo
        )
        vm.chapters = [ch1, ch2, ch3]

        await vm.markPreviousAsRead(from: ch2)
        let markedIDs = await chapterRepo.lastMarkedReadIDs
        #expect(Set(markedIDs) == Set([10, 20]))

        await vm.recordChapterOpened(ch3)
        let recorded = await historyRepo.recordedChapterIDs
        #expect(recorded == [30])
    }

    @Test("Prompts category assignment sheet when favoriting with existing categories")
    func favoritePromptsCategoryPicker() async {
        let mangaRepo = InMemoryMangaRepository()
        let categoryRepo = InMemoryCategoryRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Test", isFavorite: false))
        let cat = await categoryRepo.seed(ShioriCore.Category(name: "Reading"))

        let vm = MangaDetailViewModel(
            mangaID: 1,
            mangaRepository: mangaRepo,
            chapterRepository: InMemoryChapterRepository(),
            categoryRepository: categoryRepo,
            historyRepository: InMemoryHistoryRepository()
        )
        vm.manga = await mangaRepo.items[1]
        vm.categories = [cat]

        await vm.toggleFavorite()
        #expect(vm.isShowingCategorySheet == true)
    }

    @Test("Formats whole and fractional chapter numbers cleanly")
    func chapterNumberFormatting() {
        #expect(MangaDetailViewModel.formatChapterNumber(12.0) == "12")
        #expect(MangaDetailViewModel.formatChapterNumber(12.5) == "12.5")
    }

    @Test("Resolves webViewURL for online sources and hides it for local/fixture sources")
    func webViewURLResolution() {
        let vm = MangaDetailViewModel(
            mangaID: 1,
            mangaRepository: InMemoryMangaRepository(),
            chapterRepository: InMemoryChapterRepository(),
            categoryRepository: InMemoryCategoryRepository(),
            historyRepository: InMemoryHistoryRepository()
        )

        vm.manga = Manga(id: 1, sourceID: "fixture", url: "/series/1", title: "Fixture")
        vm.sourceBaseURL = "https://example.org"
        #expect(vm.webViewURL == nil)

        vm.manga = Manga(id: 1, sourceID: "local", url: "/local/1", title: "Local")
        #expect(vm.webViewURL == nil)

        vm.manga = Manga(id: 1, sourceID: "en.mangadex", url: "/title/abc", title: "Online Relative")
        vm.sourceBaseURL = "https://mangadex.org"
        #expect(vm.webViewURL?.absoluteString == "https://mangadex.org/title/abc")

        vm.manga = Manga(id: 1, sourceID: "en.webtoon", url: "https://www.webtoons.com/en/romance/test/list?title_no=123", title: "Online Direct")
        vm.sourceBaseURL = "https://other.example.org"
        #expect(vm.webViewURL?.absoluteString == "https://www.webtoons.com/en/romance/test/list?title_no=123")
    }
}
