import Foundation
import Testing
@testable import ShioriCore

private actor FakeMangaRepository: MangaRepository {
    private var storage: [Int64: Manga] = [:]
    private var nextID: Int64 = 1

    nonisolated func observeLibrary(query: LibraryQuery) -> AsyncThrowingStream<[LibraryMangaSummary], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let matches = await self.currentLibrary(query: query)
                continuation.yield(matches)
                continuation.finish()
            }
        }
    }

    private func currentLibrary(query: LibraryQuery) -> [LibraryMangaSummary] {
        storage.values
            .filter { $0.isFavorite }
            .filter { query.searchText.isEmpty || $0.title.localizedStandardContains(query.searchText) }
            .compactMap { manga -> LibraryMangaSummary? in
                guard let id = manga.id else { return nil }
                return LibraryMangaSummary(id: id, title: manga.title, sourceID: manga.sourceID, status: manga.status)
            }
    }

    nonisolated func observeManga(id: Int64) -> AsyncThrowingStream<Manga?, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let manga = try? await self.fetchManga(id: id)
                continuation.yield(manga)
                continuation.finish()
            }
        }
    }

    func fetchManga(id: Int64) async throws -> Manga? { storage[id] }

    func upsertManga(_ manga: Manga) async throws -> Manga {
        let assignedID = manga.id ?? nextID
        if manga.id == nil { nextID += 1 }
        let saved = Manga(
            id: assignedID,
            sourceID: manga.sourceID,
            url: manga.url,
            title: manga.title,
            isFavorite: manga.isFavorite,
            readingModeOverride: manga.readingModeOverride
        )
        storage[assignedID] = saved
        return saved
    }

    func setFavorite(mangaID: Int64, isFavorite: Bool, categoryIDs: [Int64]?) async throws {
        guard var manga = storage[mangaID] else { return }
        manga.isFavorite = isFavorite
        storage[mangaID] = manga
    }

    func updateReadingMode(mangaID: Int64, mode: ReadingMode?) async throws {
        guard var manga = storage[mangaID] else { return }
        manga.readingModeOverride = mode
        storage[mangaID] = manga
    }
}

private actor FakeChapterRepository: ChapterRepository {
    private var chapters: [Int64: Chapter] = [:]
    private var nextID: Int64 = 1

    nonisolated func observeChapters(mangaID: Int64, filter: ChapterFilter, sort: ChapterSort) -> AsyncThrowingStream<[Chapter], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let items = await self.currentChapters(mangaID: mangaID)
                continuation.yield(items)
                continuation.finish()
            }
        }
    }

    private func currentChapters(mangaID: Int64) -> [Chapter] {
        Array(chapters.values.filter { $0.mangaID == mangaID })
    }

    func fetchChapters(mangaID: Int64) async throws -> [Chapter] {
        currentChapters(mangaID: mangaID)
    }

    func mergeRemoteChapters(mangaID: Int64, chapters remote: [RemoteChapterDTO]) async throws -> ChapterMergeResult {
        var inserted = 0
        var updated = 0
        for item in remote {
            if let existing = chapters.values.first(where: { $0.mangaID == mangaID && $0.url == item.url }),
               let id = existing.id {
                var copy = existing
                copy.name = item.name
                chapters[id] = copy
                updated += 1
            } else {
                let id = nextID
                nextID += 1
                chapters[id] = Chapter(id: id, mangaID: mangaID, url: item.url, name: item.name, chapterNumber: item.chapterNumber)
                inserted += 1
            }
        }
        return ChapterMergeResult(insertedCount: inserted, updatedCount: updated)
    }

    func updateProgress(chapterID: Int64, lastPage: Int, totalPages: Int?, isRead: Bool) async throws {
        guard var chapter = chapters[chapterID] else { return }
        chapter.lastPageRead = lastPage
        chapter.totalPages = totalPages
        chapter.isRead = isRead
        chapters[chapterID] = chapter
    }

    func setRead(chapterIDs: [Int64], isRead: Bool) async throws {
        for id in chapterIDs {
            chapters[id]?.isRead = isRead
        }
    }

    func setBookmarked(chapterIDs: [Int64], isBookmarked: Bool) async throws {
        for id in chapterIDs {
            chapters[id]?.isBookmarked = isBookmarked
        }
    }
}

private actor FakeCategoryRepository: CategoryRepository {
    private var items: [ShioriCore.Category] = []
    private var nextID: Int64 = 1

    nonisolated func observeCategories() -> AsyncThrowingStream<[ShioriCore.Category], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let snapshot = await self.currentCategories()
                continuation.yield(snapshot)
                continuation.finish()
            }
        }
    }

    private func currentCategories() -> [ShioriCore.Category] {
        items.sorted { $0.sortOrder < $1.sortOrder }
    }

    func createCategory(name: String) async throws -> ShioriCore.Category {
        let category = ShioriCore.Category(id: nextID, name: name, sortOrder: items.count)
        nextID += 1
        items.append(category)
        return category
    }

    func renameCategory(id: Int64, name: String) async throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].name = name
    }

    func reorderCategories(orderedIDs: [Int64]) async throws {
        for (order, id) in orderedIDs.enumerated() {
            if let idx = items.firstIndex(where: { $0.id == id }) {
                items[idx].sortOrder = order
            }
        }
    }

    func deleteCategory(id: Int64) async throws {
        items.removeAll { $0.id == id }
    }

    private var assignments: [Int64: Set<Int64>] = [:]

    nonisolated func observeCategoryIDs(forMangaID mangaID: Int64) -> AsyncThrowingStream<Set<Int64>, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let ids = await self.currentCategoryIDs(forMangaID: mangaID)
                continuation.yield(ids)
                continuation.finish()
            }
        }
    }

    private func currentCategoryIDs(forMangaID mangaID: Int64) -> Set<Int64> {
        assignments[mangaID] ?? []
    }

    func assignCategories(mangaID: Int64, categoryIDs: [Int64]) async throws {
        assignments[mangaID] = Set(categoryIDs)
    }
}

private actor FakeHistoryRepository: HistoryRepository {
    private var entries: [HistoryEntry] = []

    nonisolated func observeHistory(search: String?, limit: Int) -> AsyncThrowingStream<[HistoryEntry], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let slice = await self.currentHistory(limit: limit)
                continuation.yield(slice)
                continuation.finish()
            }
        }
    }

    private func currentHistory(limit: Int) -> [HistoryEntry] {
        Array(entries.prefix(limit))
    }

    func recordRead(mangaID: Int64, chapterID: Int64, at date: Date) async throws {
        entries.append(HistoryEntry(id: Int64(entries.count + 1), mangaID: mangaID, mangaTitle: "Manga", chapterID: chapterID, chapterName: "Ch. 1", lastReadAt: date))
    }

    func deleteEntry(id: Int64) async throws {
        entries.removeAll { $0.id == id }
    }

    func clearAll() async throws {
        entries.removeAll()
    }
}

private actor FakeSourceRepository: SourceRepository {
    private var sources: [String: MangaSource] = [:]

    nonisolated func observeSources(includeDisabled: Bool) -> AsyncThrowingStream<[MangaSource], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let items = await self.currentSources(includeDisabled: includeDisabled)
                continuation.yield(items)
                continuation.finish()
            }
        }
    }

    private func currentSources(includeDisabled: Bool) -> [MangaSource] {
        Array(sources.values.filter { includeDisabled || $0.isEnabled })
    }

    func fetchSource(id: String) async throws -> MangaSource? { sources[id] }
    func upsertSource(_ source: MangaSource) async throws { sources[source.id] = source }
    func setEnabled(sourceID: String, isEnabled: Bool) async throws { sources[sourceID]?.isEnabled = isEnabled }
    func setPinned(sourceID: String, isPinned: Bool) async throws { sources[sourceID]?.isPinned = isPinned }
}

private struct FakeSourceClient: SourceClient {
    let sourceID = "en.fake"

    func getPopularManga(page: Int) async throws -> MangaPageDTO {
        MangaPageDTO(entries: [RemoteMangaDTO(url: "/1", title: "Demo")], hasNextPage: false)
    }

    func getLatestUpdates(page: Int) async throws -> MangaPageDTO {
        try await getPopularManga(page: page)
    }

    func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO {
        MangaPageDTO(entries: [RemoteMangaDTO(url: "/1", title: query)], hasNextPage: false)
    }

    func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO {
        RemoteMangaDTO(url: mangaURL, title: "Demo", status: .completed)
    }

    func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] {
        [RemoteChapterDTO(url: "\(mangaURL)/ch-1", name: "Chapter 1", chapterNumber: 1)]
    }

    func getPageList(chapterURL: String) async throws -> [RemotePageDTO] {
        [RemotePageDTO(index: 0, imageURL: "https://example.org/p0.jpg")]
    }

    func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
        ImageRequestDTO(url: page.imageURL ?? "", headers: ["Referer": "https://example.org/"])
    }

    func getFilterList() async throws -> [FilterDefinition] {
        [.checkbox(key: "completed", name: "Completed")]
    }
}

private struct FakePageSource: PageSource {
    func loadPages() async throws -> [Page] {
        [Page(index: 0, imageURL: "0000.jpg")]
    }

    func loadImageData(for page: Page) async throws -> Data {
        Data([0xFF, 0xD8, 0xFF])
    }

    func refreshPageList() async throws -> [Page] {
        try await loadPages()
    }
}

private final class FakeSettingsStore: AppSettingsStore, @unchecked Sendable {
    var current = AppSettings()
    func loadSettings() -> AppSettings { current }
    func saveSettings(_ settings: AppSettings) { current = settings }
}

@Suite("ShioriCore Protocol Contracts (Sendable Fakes)")
struct ProtocolFakesTests {
    @Test("Exercises all 8 core protocols under Swift 6 strict concurrency")
    func exerciseAllProtocols() async throws {
        let mangaRepo = FakeMangaRepository()
        let saved = try await mangaRepo.upsertManga(Manga(sourceID: "en.fake", url: "/1", title: "Demo"))
        let mangaID = try #require(saved.id)
        try await mangaRepo.setFavorite(mangaID: mangaID, isFavorite: true, categoryIDs: nil)
        try await mangaRepo.updateReadingMode(mangaID: mangaID, mode: .webtoon)

        let fetched = try await mangaRepo.fetchManga(id: mangaID)
        #expect(fetched?.isFavorite == true)
        #expect(fetched?.readingModeOverride == .webtoon)

        let chapterRepo = FakeChapterRepository()
        let merge = try await chapterRepo.mergeRemoteChapters(mangaID: mangaID, chapters: [
            RemoteChapterDTO(url: "/1/ch-1", name: "Chapter 1", chapterNumber: 1)
        ])
        #expect(merge.insertedCount == 1)

        var chapters: [Chapter] = []
        for try await batch in chapterRepo.observeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending) {
            chapters = batch
        }
        let chapterID = try #require(chapters.first?.id)
        try await chapterRepo.updateProgress(chapterID: chapterID, lastPage: 12, totalPages: 20, isRead: true)
        try await chapterRepo.setBookmarked(chapterIDs: [chapterID], isBookmarked: true)

        let categoryRepo = FakeCategoryRepository()
        let cat = try await categoryRepo.createCategory(name: "Reading")
        try await categoryRepo.renameCategory(id: try #require(cat.id), name: "Active")
        try await categoryRepo.deleteCategory(id: try #require(cat.id))

        let historyRepo = FakeHistoryRepository()
        try await historyRepo.recordRead(mangaID: mangaID, chapterID: chapterID, at: .now)
        try await historyRepo.clearAll()

        let sourceRepo = FakeSourceRepository()
        try await sourceRepo.upsertSource(MangaSource(id: "en.fake", name: "Fake", lang: "en"))
        try await sourceRepo.setEnabled(sourceID: "en.fake", isEnabled: false)
        #expect(try await sourceRepo.fetchSource(id: "en.fake")?.isEnabled == false)

        let client = FakeSourceClient()
        let catalog = try await client.getPopularManga(page: 1)
        let pages = try await client.getPageList(chapterURL: "/1/ch-1")
        let req = try await client.getImageRequest(page: try #require(pages.first))
        #expect(catalog.entries.count == 1)
        #expect(req.headers["Referer"] == "https://example.org/")

        let pageSource = FakePageSource()
        let loadedPages = try await pageSource.loadPages()
        let bytes = try await pageSource.loadImageData(for: try #require(loadedPages.first))
        #expect(bytes.starts(with: [0xFF, 0xD8, 0xFF]))

        let settings = FakeSettingsStore()
        var custom = AppSettings()
        custom.defaultReadingMode = .webtoon
        settings.saveSettings(custom)
        #expect(settings.loadSettings().defaultReadingMode == .webtoon)
    }
}
