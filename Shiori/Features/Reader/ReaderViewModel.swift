import Foundation
import Observation
import ShioriCore
import ShioriDownloads
import ShioriReader
import ShioriSync

/// MVVM ViewModel coordinating reader state, page loading, preloading, progress auto-save, and chapter transitions.
@MainActor
@Observable
final class ReaderViewModel {
    let mangaID: Int64
    private let initialChapterID: Int64
    private let initialPageOverride: Int?

    private let mangaRepository: any MangaRepository
    private let chapterRepository: any ChapterRepository
    private let historyRepository: any HistoryRepository
    private let settingsStore: any AppSettingsStore
    private let pageSourceFactory: any PageSourceFactory
    private let trackerSyncCoordinator: TrackerSyncCoordinator?
    private let downloadCoordinator: DownloadCoordinator?
    let pageImagePipeline: PageImagePipeline

    var manga: Manga?
    var orderedChapters: [Chapter] = []
    var currentChapter: Chapter?
    var currentPageSource: (any PageSource)?
    var pages: [Page] = []
    var aspectRatios: [Int: Double] = [:]
    var currentPageIndex: Int = 0
    var scrollProgress: Double = 0
    var chapterLoadToken: Int = 0
    var jumpRequestToken: Int = 0
    var isLoading = false
    var errorMessage: String?

    var settings: ReaderSettings
    var isHUDVisible = false
    var isShowingSettingsSheet = false
    var hapticsTrigger = 0

    @ObservationIgnored private var progressSaveTask: Task<Void, Never>?
    @ObservationIgnored private var lastSavedPageIndex: Int?
    @ObservationIgnored private var lastSavedReadState = false

    var effectiveReadingMode: ReadingMode {
        manga?.readingModeOverride ?? settings.readingMode
    }

    var isWebtoonMode: Bool {
        effectiveReadingMode == .webtoon || effectiveReadingMode == .continuousVertical
    }

    var isCurrentChapterBookmarked: Bool {
        currentChapter?.isBookmarked ?? false
    }

    var nextTransition: ChapterTransitionInfo? {
        guard let currentChapter else { return nil }
        return ChapterNavigator.nextTransition(from: currentChapter, in: orderedChapters)
    }

    var previousTransition: ChapterTransitionInfo? {
        guard let currentChapter else { return nil }
        return ChapterNavigator.previousTransition(from: currentChapter, in: orderedChapters)
    }

    var pageReadout: String {
        guard !pages.isEmpty else { return "0 / 0" }
        return "\(min(currentPageIndex + 1, pages.count)) / \(pages.count)"
    }

    init(
        mangaID: Int64,
        chapterID: Int64,
        initialPage: Int? = nil,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        historyRepository: any HistoryRepository,
        settingsStore: any AppSettingsStore,
        pageSourceFactory: any PageSourceFactory,
        pageImagePipeline: PageImagePipeline,
        trackerSyncCoordinator: TrackerSyncCoordinator? = nil,
        downloadCoordinator: DownloadCoordinator? = nil
    ) {
        self.mangaID = mangaID
        self.initialChapterID = chapterID
        self.initialPageOverride = initialPage
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.historyRepository = historyRepository
        self.settingsStore = settingsStore
        self.pageSourceFactory = pageSourceFactory
        self.pageImagePipeline = pageImagePipeline
        self.trackerSyncCoordinator = trackerSyncCoordinator
        self.downloadCoordinator = downloadCoordinator
        self.settings = settingsStore.loadSettings().readerSettings
    }

    func loadInitialChapter() async {
        isLoading = true
        errorMessage = nil
        do {
            let loadedManga = try await mangaRepository.fetchManga(id: mangaID)
            let chapters = try await chapterRepository.fetchChapters(mangaID: mangaID)
            self.manga = loadedManga
            self.orderedChapters = ChapterNavigator.orderedChapters(chapters)

            guard let target = orderedChapters.first(where: { $0.id == initialChapterID }) ?? orderedChapters.first else {
                errorMessage = String(localized: "Chapter could not be found.")
                isLoading = false
                return
            }

            try await activateChapter(target, explicitPage: initialPageOverride)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func goToNextChapter() async {
        guard let target = nextTransition?.targetChapter else { return }
        await transition(to: target)
    }

    func goToPreviousChapter() async {
        guard let target = previousTransition?.targetChapter else { return }
        await transition(to: target)
    }

    func pageDidChange(to index: Int) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(index, 0), pages.count - 1)
        guard clamped != currentPageIndex else { return }
        currentPageIndex = clamped
        updatePreloadWindow()
        scheduleProgressSave()
    }

    func scrollProgressDidChange(_ progress: Double) {
        let clamped = min(max(progress, 0), 1)
        scrollProgress = clamped
        if clamped >= 0.95 && !lastSavedReadState {
            scheduleProgressSave(forceMarkRead: true)
        }
    }

    func recordAspectRatio(_ ratio: Double, forPageIndex index: Int) {
        guard ratio > 0 else { return }
        if abs((aspectRatios[index] ?? 0) - ratio) > 0.01 {
            aspectRatios[index] = ratio
        }
    }

    func jumpToPage(_ index: Int) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(index, 0), pages.count - 1)
        currentPageIndex = clamped
        jumpRequestToken += 1
        updatePreloadWindow()
        scheduleProgressSave()
    }

    func handleTap(normalizedX: Double, normalizedY: Double) {
        let action = TapZoneMapper.action(
            normalizedX: normalizedX,
            normalizedY: normalizedY,
            layout: settings.tapZoneLayout,
            readingMode: effectiveReadingMode,
            invertTapZones: settings.invertTapZones
        )
        switch action {
        case .toggleHUD:
            isHUDVisible.toggle()
        case .next:
            if currentPageIndex + 1 < pages.count {
                jumpToPage(currentPageIndex + 1)
            } else {
                Task { await goToNextChapter() }
            }
        case .previous:
            if currentPageIndex - 1 >= 0 {
                jumpToPage(currentPageIndex - 1)
            } else {
                Task { await goToPreviousChapter() }
            }
        case .none:
            break
        }
    }

    func toggleCurrentChapterBookmark() async {
        guard var chapter = currentChapter, let id = chapter.id else { return }
        let updated = !chapter.isBookmarked
        do {
            try await chapterRepository.setBookmarked(chapterIDs: [id], isBookmarked: updated)
            chapter.isBookmarked = updated
            currentChapter = chapter
            if let idx = orderedChapters.firstIndex(where: { $0.id == id }) {
                orderedChapters[idx].isBookmarked = updated
            }
            hapticsTrigger += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateGlobalSettings(_ updated: ReaderSettings) {
        settings = updated
        var appSettings = settingsStore.loadSettings()
        appSettings.readerSettings = updated
        settingsStore.saveSettings(appSettings)
    }

    func setPerMangaReadingMode(_ mode: ReadingMode?) async {
        manga?.readingModeOverride = mode
        do {
            try await mangaRepository.updateReadingMode(mangaID: mangaID, mode: mode)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func flushProgress(forceMarkRead: Bool = false) async {
        progressSaveTask?.cancel()
        progressSaveTask = nil
        guard var chapter = currentChapter, let chapterID = chapter.id, !pages.isEmpty else { return }

        let shouldMarkRead = forceMarkRead
            || chapter.isRead
            || (!isWebtoonMode && currentPageIndex >= pages.count - 1)
            || (isWebtoonMode && scrollProgress >= 0.95)

        if lastSavedPageIndex == currentPageIndex && lastSavedReadState == shouldMarkRead {
            return
        }

        do {
            let wasRead = chapter.isRead
            try await chapterRepository.updateProgress(
                chapterID: chapterID,
                lastPage: currentPageIndex,
                totalPages: pages.count,
                isRead: shouldMarkRead
            )
            try await historyRepository.recordRead(mangaID: mangaID, chapterID: chapterID, at: .now)
            lastSavedPageIndex = currentPageIndex
            lastSavedReadState = shouldMarkRead
            chapter.lastPageRead = currentPageIndex
            chapter.totalPages = pages.count
            chapter.isRead = shouldMarkRead
            currentChapter = chapter
            if let idx = orderedChapters.firstIndex(where: { $0.id == chapterID }) {
                orderedChapters[idx] = chapter
            }
            if shouldMarkRead && !wasRead {
                await trackerSyncCoordinator?.onChapterCompleted(
                    mangaID: mangaID,
                    chapterNumber: chapter.chapterNumber
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func handleMemoryWarning() async {
        guard let chapterID = currentChapter?.id else { return }
        await pageImagePipeline.handleMemoryWarning(keepingAround: currentPageIndex, chapterID: chapterID)
    }

    func cleanup() {
        progressSaveTask?.cancel()
        let pipeline = pageImagePipeline
        let closingChapter = currentChapter
        let sourceID = manga?.sourceID
        let coordinator = downloadCoordinator
        let mID = mangaID
        Task {
            await pipeline.cancelAllPreloads()
            if let chapterID = closingChapter?.id {
                await coordinator?.markReaderChapterInactive(chapterID)
                if closingChapter?.isRead == true, let sourceID {
                    await coordinator?.handleChapterMarkedRead(sourceID: sourceID, mangaID: mID, chapterID: chapterID)
                }
            }
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func transition(to target: Chapter) async {
        await flushProgress()
        let previousChapter = currentChapter
        isLoading = true
        errorMessage = nil
        do {
            try await activateChapter(target, explicitPage: 0)
            if let previousID = previousChapter?.id {
                await downloadCoordinator?.markReaderChapterInactive(previousID)
                if previousChapter?.isRead == true, let sourceID = manga?.sourceID {
                    await downloadCoordinator?.handleChapterMarkedRead(
                        sourceID: sourceID,
                        mangaID: mangaID,
                        chapterID: previousID
                    )
                }
            }
            hapticsTrigger += 1
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func activateChapter(_ chapter: Chapter, explicitPage: Int?) async throws {
        guard let manga else { return }
        let source = try await pageSourceFactory.makePageSource(for: manga, chapter: chapter)
        let loadedPages = try await source.loadPages()
        if let chapterID = chapter.id {
            await downloadCoordinator?.markReaderChapterActive(chapterID)
        }

        let startPage: Int
        if let explicitPage {
            startPage = loadedPages.isEmpty ? 0 : min(max(explicitPage, 0), loadedPages.count - 1)
        } else if !chapter.isRead && chapter.lastPageRead > 0 {
            startPage = loadedPages.isEmpty ? 0 : min(chapter.lastPageRead, loadedPages.count - 1)
        } else {
            startPage = 0
        }

        currentChapter = chapter
        currentPageSource = source
        pages = loadedPages
        aspectRatios = [:]
        currentPageIndex = startPage
        scrollProgress = loadedPages.count > 1 ? Double(startPage) / Double(loadedPages.count - 1) : 0
        lastSavedPageIndex = nil
        lastSavedReadState = chapter.isRead
        chapterLoadToken += 1

        if let chapterID = chapter.id {
            try? await historyRepository.recordRead(mangaID: mangaID, chapterID: chapterID, at: .now)
        }
        updatePreloadWindow()
    }

    private func scheduleProgressSave(forceMarkRead: Bool = false) {
        progressSaveTask?.cancel()
        progressSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await flushProgress(forceMarkRead: forceMarkRead)
        }
    }

    private func updatePreloadWindow() {
        guard let chapterID = currentChapter?.id,
              let source = currentPageSource,
              !pages.isEmpty else {
            return
        }
        let snapshotPages = pages
        let index = currentPageIndex
        let pipeline = pageImagePipeline
        let useWebtoon = isWebtoonMode
        Task {
            if useWebtoon {
                await pipeline.updateWebtoonPreloadWindow(
                    around: index,
                    pages: snapshotPages,
                    chapterID: chapterID,
                    source: source
                )
            } else {
                await pipeline.updatePreloadWindow(
                    around: index,
                    pages: snapshotPages,
                    chapterID: chapterID,
                    source: source
                )
            }
        }
    }
}
