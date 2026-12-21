import Foundation
import Observation
import ShioriCore

/// MVVM ViewModel backing the Manga Detail screen and chapter list management.
@MainActor
@Observable
final class MangaDetailViewModel {
    let mangaID: Int64
    private let mangaRepository: any MangaRepository
    private let chapterRepository: any ChapterRepository
    private let categoryRepository: any CategoryRepository
    private let historyRepository: any HistoryRepository

    var manga: Manga?
    var chapters: [Chapter] = []
    var categories: [ShioriCore.Category] = []
    var assignedCategoryIDs: Set<Int64> = []
    var chapterFilter = ChapterFilter()
    var chapterSort: ChapterSort = .chapterNumberDescending
    var selectedChapterIDs: Set<Int64> = []
    var isEditingSelection = false
    var isShowingFilterSheet = false
    var isShowingCategorySheet = false
    var isShowingCoverPreview = false
    var isSynopsisExpanded = false
    var errorMessage: String?

    @ObservationIgnored private var mangaTask: Task<Void, Never>?
    @ObservationIgnored private var chaptersTask: Task<Void, Never>?
    @ObservationIgnored private var categoriesTask: Task<Void, Never>?
    @ObservationIgnored private var assignedTask: Task<Void, Never>?

    var resumeChapter: Chapter? {
        let ordered = chapters.sorted {
            if $0.chapterNumber >= 0 && $1.chapterNumber >= 0 && $0.chapterNumber != $1.chapterNumber {
                return $0.chapterNumber < $1.chapterNumber
            }
            return $0.sourceOrder < $1.sourceOrder
        }
        return ordered.first(where: { !$0.isRead }) ?? ordered.first
    }

    var primaryCTATitle: String {
        guard let chapter = resumeChapter else {
            return String(localized: "No Chapters")
        }
        let hasProgress = chapters.contains(where: { $0.isRead || $0.lastPageRead > 0 })
        if hasProgress {
            if chapter.chapterNumber >= 0 {
                return String(localized: "Continue Ch. \(Self.formatChapterNumber(chapter.chapterNumber))")
            }
            return String(localized: "Continue \(chapter.name)")
        } else {
            return String(localized: "Start")
        }
    }

    init(
        mangaID: Int64,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        categoryRepository: any CategoryRepository,
        historyRepository: any HistoryRepository
    ) {
        self.mangaID = mangaID
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.categoryRepository = categoryRepository
        self.historyRepository = historyRepository
    }

    func startObserving() {
        mangaTask?.cancel()
        mangaTask = Task {
            do {
                for try await value in mangaRepository.observeManga(id: mangaID) {
                    guard !Task.isCancelled else { return }
                    manga = value
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        categoriesTask?.cancel()
        categoriesTask = Task {
            do {
                for try await batch in categoryRepository.observeCategories() {
                    guard !Task.isCancelled else { return }
                    categories = batch
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        assignedTask?.cancel()
        assignedTask = Task {
            do {
                for try await ids in categoryRepository.observeCategoryIDs(forMangaID: mangaID) {
                    guard !Task.isCancelled else { return }
                    assignedCategoryIDs = ids
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        restartChapterObservation()
    }

    func stopObserving() {
        mangaTask?.cancel()
        chaptersTask?.cancel()
        categoriesTask?.cancel()
        assignedTask?.cancel()
    }

    func updateFilter(_ filter: ChapterFilter) {
        chapterFilter = filter
        restartChapterObservation()
    }

    func updateSort(_ sort: ChapterSort) {
        chapterSort = sort
        restartChapterObservation()
    }

    func toggleFavorite() async {
        guard let manga else { return }
        let targetFavorite = !manga.isFavorite
        do {
            try await mangaRepository.setFavorite(mangaID: mangaID, isFavorite: targetFavorite, categoryIDs: nil)
            if targetFavorite && !categories.isEmpty {
                isShowingCategorySheet = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveCategoryAssignments(_ categoryIDs: Set<Int64>) async {
        do {
            try await categoryRepository.assignCategories(mangaID: mangaID, categoryIDs: Array(categoryIDs))
            isShowingCategorySheet = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setChapterRead(_ chapter: Chapter, isRead: Bool) async {
        guard let id = chapter.id else { return }
        do {
            try await chapterRepository.setRead(chapterIDs: [id], isRead: isRead)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleChapterBookmark(_ chapter: Chapter) async {
        guard let id = chapter.id else { return }
        do {
            try await chapterRepository.setBookmarked(chapterIDs: [id], isBookmarked: !chapter.isBookmarked)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func markSelectedRead(_ isRead: Bool) async {
        let ids = Array(selectedChapterIDs)
        guard !ids.isEmpty else { return }
        do {
            try await chapterRepository.setRead(chapterIDs: ids, isRead: isRead)
            selectedChapterIDs.removeAll()
            isEditingSelection = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func bookmarkSelected(_ isBookmarked: Bool) async {
        let ids = Array(selectedChapterIDs)
        guard !ids.isEmpty else { return }
        do {
            try await chapterRepository.setBookmarked(chapterIDs: ids, isBookmarked: isBookmarked)
            selectedChapterIDs.removeAll()
            isEditingSelection = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Marks the given chapter and every earlier chapter (by `sourceOrder`) as read.
    func markPreviousAsRead(from chapter: Chapter) async {
        let ids = chapters
            .filter { $0.sourceOrder <= chapter.sourceOrder }
            .compactMap(\.id)
        guard !ids.isEmpty else { return }
        do {
            try await chapterRepository.setRead(chapterIDs: ids, isRead: true)
            selectedChapterIDs.removeAll()
            isEditingSelection = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func recordChapterOpened(_ chapter: Chapter) async {
        guard let chapterID = chapter.id else { return }
        do {
            try await historyRepository.recordRead(mangaID: mangaID, chapterID: chapterID, at: .now)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    static func formatChapterNumber(_ value: Double) -> String {
        let style = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "en_US_POSIX"))
        if value.rounded() == value {
            return value.formatted(style.precision(.fractionLength(0)).grouping(.never))
        } else {
            return value.formatted(style.precision(.fractionLength(1)).grouping(.never))
        }
    }

    private func restartChapterObservation() {
        chaptersTask?.cancel()
        let filter = chapterFilter
        let sort = chapterSort
        chaptersTask = Task {
            do {
                for try await batch in chapterRepository.observeChapters(mangaID: mangaID, filter: filter, sort: sort) {
                    guard !Task.isCancelled else { return }
                    chapters = batch
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
