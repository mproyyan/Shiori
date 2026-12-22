import Foundation
import Observation
import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriSync

/// MVVM ViewModel backing the Manga Detail screen and chapter list management.
@MainActor
@Observable
final class MangaDetailViewModel {
    let mangaID: Int64
    private let mangaRepository: any MangaRepository
    private let chapterRepository: any ChapterRepository
    private let categoryRepository: any CategoryRepository
    private let historyRepository: any HistoryRepository
    private let sourceClientRegistry: SourceClientRegistry?
    private let sourceCookieStore: SourceCookieStore?
    private let sourceRepository: (any SourceRepository)?
    private let trackerSyncCoordinator: TrackerSyncCoordinator?
    private let downloadRepository: (any DownloadRepository)?
    private let downloadCoordinator: DownloadCoordinator?

    var manga: Manga?
    var chapters: [Chapter] = []
    var queueByChapterID: [Int64: DownloadQueueItem] = [:]
    var categories: [ShioriCore.Category] = []
    var assignedCategoryIDs: Set<Int64> = []
    var chapterFilter = ChapterFilter()
    var chapterSort: ChapterSort = .chapterNumberDescending
    var selectedChapterIDs: Set<Int64> = []
    var isEditingSelection = false
    var isShowingFilterSheet = false
    var isShowingCategorySheet = false
    var isShowingCoverPreview = false
    var isShowingTrackingSheet = false
    var isShowingWebView = false
    var isSynopsisExpanded = false
    var isRefreshingFromSource = false
    var refreshBanner: String?
    var challengeURL: URL?
    var sourceBaseURL: String?
    var isSourceDisabled = false
    var errorMessage: String?

    @ObservationIgnored private var didAttemptAutoRefresh = false

    @ObservationIgnored private var mangaTask: Task<Void, Never>?
    @ObservationIgnored private var chaptersTask: Task<Void, Never>?
    @ObservationIgnored private var queueTask: Task<Void, Never>?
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
        historyRepository: any HistoryRepository,
        sourceClientRegistry: SourceClientRegistry? = nil,
        sourceCookieStore: SourceCookieStore? = nil,
        sourceRepository: (any SourceRepository)? = nil,
        trackerSyncCoordinator: TrackerSyncCoordinator? = nil,
        downloadRepository: (any DownloadRepository)? = nil,
        downloadCoordinator: DownloadCoordinator? = nil
    ) {
        self.mangaID = mangaID
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.categoryRepository = categoryRepository
        self.historyRepository = historyRepository
        self.sourceClientRegistry = sourceClientRegistry
        self.sourceCookieStore = sourceCookieStore
        self.sourceRepository = sourceRepository
        self.trackerSyncCoordinator = trackerSyncCoordinator
        self.downloadRepository = downloadRepository
        self.downloadCoordinator = downloadCoordinator
    }

    func startObserving() {
        mangaTask?.cancel()
        mangaTask = Task {
            do {
                for try await value in mangaRepository.observeManga(id: mangaID) {
                    guard !Task.isCancelled else { return }
                    manga = value
                    if let value {
                        sourceBaseURL = (try? await sourceRepository?.fetchSource(id: value.sourceID))?.baseURL
                    } else {
                        sourceBaseURL = nil
                    }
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

        if let downloadRepository {
            queueTask?.cancel()
            queueTask = Task {
                do {
                    for try await batch in downloadRepository.observeQueueForManga(mangaID: mangaID) {
                        guard !Task.isCancelled else { return }
                        queueByChapterID = Dictionary(uniqueKeysWithValues: batch.map { ($0.chapterID, $0) })
                    }
                } catch is CancellationError {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }

        restartChapterObservation()
    }

    func stopObserving() {
        mangaTask?.cancel()
        chaptersTask?.cancel()
        queueTask?.cancel()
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
            if isRead {
                await trackerSyncCoordinator?.onChapterCompleted(mangaID: mangaID, chapterNumber: chapter.chapterNumber)
                if let sourceID = manga?.sourceID {
                    await downloadCoordinator?.handleChapterMarkedRead(sourceID: sourceID, mangaID: mangaID, chapterID: id)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Downloads

    var canDownload: Bool {
        downloadCoordinator != nil
    }

    func handleDownloadAction(for chapter: Chapter) async {
        guard let id = chapter.id else { return }
        if chapter.isDownloaded {
            await deleteDownload(chapter)
            return
        }
        if let item = queueByChapterID[id] {
            switch item.state {
            case .queued, .fetchingPages, .downloading:
                await pauseDownload(chapter)
            case .paused:
                await resumeDownload(chapter)
            case .failed:
                await retryDownload(chapter)
            case .completed:
                await deleteDownload(chapter)
            }
            return
        }
        await downloadChapter(chapter)
    }

    func downloadChapter(_ chapter: Chapter) async {
        guard let id = chapter.id, let downloadCoordinator else { return }
        do {
            try await downloadCoordinator.enqueue(chapterIDs: [id])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pauseDownload(_ chapter: Chapter) async {
        guard let id = chapter.id, let downloadCoordinator else { return }
        await downloadCoordinator.pause(chapterID: id)
    }

    func resumeDownload(_ chapter: Chapter) async {
        guard let id = chapter.id, let downloadCoordinator else { return }
        await downloadCoordinator.resume(chapterID: id)
    }

    func retryDownload(_ chapter: Chapter) async {
        guard let id = chapter.id, let downloadCoordinator else { return }
        await downloadCoordinator.retry(chapterID: id)
    }

    func cancelDownload(_ chapter: Chapter) async {
        guard let id = chapter.id, let downloadCoordinator else { return }
        await downloadCoordinator.cancel(chapterID: id)
    }

    func deleteDownload(_ chapter: Chapter) async {
        guard let id = chapter.id, let sourceID = manga?.sourceID, let downloadCoordinator else { return }
        do {
            try await downloadCoordinator.deleteDownloadedChapter(
                sourceID: sourceID,
                mangaID: mangaID,
                chapterID: id
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func downloadSelected() async {
        guard let downloadCoordinator else { return }
        let ids = Array(selectedChapterIDs)
        guard !ids.isEmpty else { return }
        do {
            try await downloadCoordinator.enqueue(chapterIDs: ids)
            selectedChapterIDs.removeAll()
            isEditingSelection = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func downloadNextUnread(count: Int?) async {
        guard let downloadCoordinator else { return }
        let unreadOrdered = chapters
            .filter { !$0.isRead && !$0.isDownloaded }
            .sorted {
                if $0.chapterNumber >= 0 && $1.chapterNumber >= 0 && $0.chapterNumber != $1.chapterNumber {
                    return $0.chapterNumber < $1.chapterNumber
                }
                return $0.sourceOrder < $1.sourceOrder
            }
        let target = count.map { Array(unreadOrdered.prefix($0)) } ?? unreadOrdered
        let ids = target.compactMap(\.id)
        guard !ids.isEmpty else { return }
        do {
            try await downloadCoordinator.enqueue(chapterIDs: ids)
            refreshBanner = String(localized: "Queued \(ids.count) chapter(s) for download.")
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

    var isOnlineSource: Bool {
        guard let sourceID = manga?.sourceID else { return false }
        return sourceID != ShioriContract.localSourceID && sourceID != "fixture"
    }

    var webViewURL: URL? {
        guard let manga,
              manga.sourceID != ShioriContract.localSourceID,
              manga.sourceID != "fixture" else {
            return nil
        }
        if let direct = URL(string: manga.url),
           let scheme = direct.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return direct
        }
        if let sourceBaseURL,
           let base = URL(string: sourceBaseURL),
           let scheme = base.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return URL(string: manga.url, relativeTo: base)?.absoluteURL ?? base
        }
        return nil
    }

    func openWebView() {
        guard webViewURL != nil else { return }
        isShowingWebView = true
    }

    func refreshFromSourceIfEmpty() async {
        guard !didAttemptAutoRefresh,
              isOnlineSource,
              chapters.isEmpty,
              sourceClientRegistry != nil else {
            return
        }
        didAttemptAutoRefresh = true
        await refreshFromSource()
    }

    /// Fetches updated metadata and chapters from the owning online extension and merges non-destructively.
    func refreshFromSource() async {
        guard let currentManga = manga,
              let sourceClientRegistry,
              currentManga.sourceID != ShioriContract.localSourceID,
              currentManga.sourceID != "fixture",
              !isRefreshingFromSource else {
            return
        }

        isRefreshingFromSource = true
        isSourceDisabled = false
        refreshBanner = nil
        defer { isRefreshingFromSource = false }

        do {
            let client = try await sourceClientRegistry.client(for: currentManga.sourceID)
            let details = try await client.getMangaDetails(mangaURL: currentManga.url)
            let updatedManga = Manga(
                id: currentManga.id,
                sourceID: currentManga.sourceID,
                url: currentManga.url,
                title: details.title,
                altTitles: details.altTitles ?? currentManga.altTitles,
                author: details.author ?? currentManga.author,
                artist: details.artist ?? currentManga.artist,
                description: details.description ?? currentManga.description,
                genres: details.genres ?? currentManga.genres,
                status: details.status?.domainStatus ?? currentManga.status,
                thumbnailURL: details.thumbnailURL ?? currentManga.thumbnailURL,
                isFavorite: currentManga.isFavorite,
                dateAdded: currentManga.dateAdded,
                lastUpdated: .now,
                lastViewedAt: .now,
                readingModeOverride: currentManga.readingModeOverride,
                updateStrategy: currentManga.updateStrategy,
                viewerFlags: currentManga.viewerFlags
            )
            _ = try await mangaRepository.upsertManga(updatedManga)

            let remoteChapters = try await client.getChapterList(mangaURL: currentManga.url)
            let merge = try await chapterRepository.mergeRemoteChapters(
                mangaID: mangaID,
                chapters: remoteChapters
            )

            if merge.insertedCount > 0 {
                refreshBanner = String(localized: "Added \(merge.insertedCount) new chapter(s).")
            } else {
                refreshBanner = String(localized: "Up to date.")
            }
        } catch let error as SourceError {
            switch error {
            case .sourceDisabled:
                isSourceDisabled = true
            case .challengeRequired(let url):
                challengeURL = url
            default:
                errorMessage = error.localizedDescription
            }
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
