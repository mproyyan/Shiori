import Foundation
import ShioriCore

/// Shared in-memory repository fakes used across `ShioriTests` ViewModel unit tests.
actor InMemoryMangaRepository: MangaRepository {
    var items: [Int64: Manga] = [:]
    var nextID: Int64 = 1
    var recordedQueries: [LibraryQuery] = []

    func seed(_ manga: Manga) -> Manga {
        let id = manga.id ?? nextID
        if manga.id == nil { nextID += 1 }
        let saved = Manga(
            id: id,
            sourceID: manga.sourceID,
            url: manga.url,
            title: manga.title,
            altTitles: manga.altTitles,
            author: manga.author,
            artist: manga.artist,
            description: manga.description,
            genres: manga.genres,
            status: manga.status,
            thumbnailURL: manga.thumbnailURL,
            isFavorite: manga.isFavorite,
            dateAdded: manga.dateAdded,
            readingModeOverride: manga.readingModeOverride
        )
        items[id] = saved
        return saved
    }

    nonisolated func observeLibrary(query: LibraryQuery) -> AsyncThrowingStream<[LibraryMangaSummary], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let batch = await self.computeLibrary(query: query)
                continuation.yield(batch)
                continuation.finish()
            }
        }
    }

    private func computeLibrary(query: LibraryQuery) -> [LibraryMangaSummary] {
        recordedQueries.append(query)
        return items.values
            .filter { $0.isFavorite }
            .filter { query.searchText.isEmpty || $0.title.localizedStandardContains(query.searchText) }
            .compactMap { manga -> LibraryMangaSummary? in
                guard let id = manga.id else { return nil }
                return LibraryMangaSummary(id: id, title: manga.title, sourceID: manga.sourceID, status: manga.status)
            }
            .sorted { $0.title < $1.title }
    }

    nonisolated func observeManga(id: Int64) -> AsyncThrowingStream<Manga?, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let value = try? await self.fetchManga(id: id)
                continuation.yield(value)
                continuation.finish()
            }
        }
    }

    func fetchManga(id: Int64) async throws -> Manga? { items[id] }

    func upsertManga(_ manga: Manga) async throws -> Manga {
        seed(manga)
    }

    func setFavorite(mangaID: Int64, isFavorite: Bool, categoryIDs: [Int64]?) async throws {
        items[mangaID]?.isFavorite = isFavorite
    }

    func updateReadingMode(mangaID: Int64, mode: ReadingMode?) async throws {
        items[mangaID]?.readingModeOverride = mode
    }
}

actor InMemoryChapterRepository: ChapterRepository {
    var items: [Int64: Chapter] = [:]
    var lastMarkedReadIDs: [Int64] = []
    var lastMarkedReadValue: Bool?
    var lastBookmarkedIDs: [Int64] = []

    func seed(_ chapters: [Chapter]) {
        for ch in chapters {
            if let id = ch.id { items[id] = ch }
        }
    }

    nonisolated func observeChapters(mangaID: Int64, filter: ChapterFilter, sort: ChapterSort) -> AsyncThrowingStream<[Chapter], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let batch = await self.computeChapters(mangaID: mangaID, filter: filter, sort: sort)
                continuation.yield(batch)
                continuation.finish()
            }
        }
    }

    private func computeChapters(mangaID: Int64, filter: ChapterFilter, sort: ChapterSort) -> [Chapter] {
        items.values
            .filter { $0.mangaID == mangaID }
            .filter { (!filter.bookmarkedOnly || $0.isBookmarked) }
            .filter { (filter.showRead && $0.isRead) || (filter.showUnread && !$0.isRead) }
            .sorted { $0.sourceOrder < $1.sourceOrder }
    }

    func fetchChapters(mangaID: Int64) async throws -> [Chapter] {
        computeChapters(mangaID: mangaID, filter: ChapterFilter(), sort: .chapterNumberAscending)
    }

    func mergeRemoteChapters(mangaID: Int64, chapters: [RemoteChapterDTO]) async throws -> ChapterMergeResult {
        ChapterMergeResult(insertedCount: 0, updatedCount: 0)
    }

    func updateProgress(chapterID: Int64, lastPage: Int, totalPages: Int?, isRead: Bool) async throws {
        items[chapterID]?.lastPageRead = lastPage
        items[chapterID]?.totalPages = totalPages
        items[chapterID]?.isRead = isRead
    }

    func setRead(chapterIDs: [Int64], isRead: Bool) async throws {
        lastMarkedReadIDs = chapterIDs
        lastMarkedReadValue = isRead
        for id in chapterIDs { items[id]?.isRead = isRead }
    }

    func setBookmarked(chapterIDs: [Int64], isBookmarked: Bool) async throws {
        lastBookmarkedIDs = chapterIDs
        for id in chapterIDs { items[id]?.isBookmarked = isBookmarked }
    }
}

actor InMemoryCategoryRepository: CategoryRepository {
    var items: [ShioriCore.Category] = []
    var assignments: [Int64: Set<Int64>] = [:]
    var nextID: Int64 = 1

    func seed(_ category: ShioriCore.Category) -> ShioriCore.Category {
        let id = category.id ?? nextID
        if category.id == nil { nextID += 1 }
        let saved = ShioriCore.Category(id: id, name: category.name, sortOrder: category.sortOrder)
        items.append(saved)
        return saved
    }

    nonisolated func observeCategories() -> AsyncThrowingStream<[ShioriCore.Category], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let batch = await self.sortedCategories()
                continuation.yield(batch)
                continuation.finish()
            }
        }
    }

    private func sortedCategories() -> [ShioriCore.Category] {
        items.sorted { $0.sortOrder < $1.sortOrder }
    }

    nonisolated func observeCategoryIDs(forMangaID mangaID: Int64) -> AsyncThrowingStream<Set<Int64>, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let set = await self.currentAssignments(mangaID: mangaID)
                continuation.yield(set)
                continuation.finish()
            }
        }
    }

    private func currentAssignments(mangaID: Int64) -> Set<Int64> {
        assignments[mangaID] ?? []
    }

    func createCategory(name: String) async throws -> ShioriCore.Category {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CategoryError.emptyName }
        if items.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            throw CategoryError.duplicateName(trimmed)
        }
        return seed(ShioriCore.Category(name: trimmed, sortOrder: items.count))
    }

    func renameCategory(id: Int64, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CategoryError.emptyName }
        if items.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            throw CategoryError.duplicateName(trimmed)
        }
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].name = trimmed
        }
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
        for mangaID in Array(assignments.keys) {
            assignments[mangaID]?.remove(id)
        }
    }

    func assignCategories(mangaID: Int64, categoryIDs: [Int64]) async throws {
        assignments[mangaID] = Set(categoryIDs)
    }
}

actor InMemoryHistoryRepository: HistoryRepository {
    var items: [HistoryEntry] = []
    var recordedChapterIDs: [Int64] = []
    var cleared = false

    func seed(_ entries: [HistoryEntry]) {
        items = entries
    }

    nonisolated func observeHistory(search: String?, limit: Int) -> AsyncThrowingStream<[HistoryEntry], Error> {
        AsyncThrowingStream { continuation in
            Task {
                let batch = await self.filtered(search: search, limit: limit)
                continuation.yield(batch)
                continuation.finish()
            }
        }
    }

    private func filtered(search: String?, limit: Int) -> [HistoryEntry] {
        let query = search?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Array(
            items
                .filter { query.isEmpty || $0.mangaTitle.localizedStandardContains(query) }
                .prefix(limit)
        )
    }

    func recordRead(mangaID: Int64, chapterID: Int64, at date: Date) async throws {
        recordedChapterIDs.append(chapterID)
    }

    func deleteEntry(id: Int64) async throws {
        items.removeAll { $0.id == id }
    }

    func clearAll() async throws {
        cleared = true
        items.removeAll()
    }
}

final class InMemorySettingsStore: AppSettingsStore, @unchecked Sendable {
    var settings = AppSettings()
    func loadSettings() -> AppSettings { settings }
    func saveSettings(_ settings: AppSettings) { self.settings = settings }
}
