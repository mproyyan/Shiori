import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriSync
import SwiftUI

/// Full Manga Detail screen featuring metadata header, favorite/category actions, and chapter list management.
struct MangaDetailView: View {
    @State private var viewModel: MangaDetailViewModel
    private let sourceCookieStore: SourceCookieStore?
    private let trackerRepository: (any TrackerRepository)?
    private let trackerSyncCoordinator: TrackerSyncCoordinator?
    let onOpenReader: (Int64, Int64, Int?) -> Void
    let onMigrate: ((Int64) -> Void)?

    init(
        mangaID: Int64,
        mangaRepository: any MangaRepository,
        chapterRepository: any ChapterRepository,
        categoryRepository: any CategoryRepository,
        historyRepository: any HistoryRepository,
        sourceClientRegistry: SourceClientRegistry? = nil,
        sourceCookieStore: SourceCookieStore? = nil,
        sourceRepository: (any SourceRepository)? = nil,
        trackerRepository: (any TrackerRepository)? = nil,
        trackerSyncCoordinator: TrackerSyncCoordinator? = nil,
        downloadRepository: (any DownloadRepository)? = nil,
        downloadCoordinator: DownloadCoordinator? = nil,
        onOpenReader: @escaping (Int64, Int64, Int?) -> Void,
        onMigrate: ((Int64) -> Void)? = nil
    ) {
        _viewModel = State(
            initialValue: MangaDetailViewModel(
                mangaID: mangaID,
                mangaRepository: mangaRepository,
                chapterRepository: chapterRepository,
                categoryRepository: categoryRepository,
                historyRepository: historyRepository,
                sourceClientRegistry: sourceClientRegistry,
                sourceCookieStore: sourceCookieStore,
                sourceRepository: sourceRepository,
                trackerSyncCoordinator: trackerSyncCoordinator,
                downloadRepository: downloadRepository,
                downloadCoordinator: downloadCoordinator
            )
        )
        self.sourceCookieStore = sourceCookieStore
        self.trackerRepository = trackerRepository
        self.trackerSyncCoordinator = trackerSyncCoordinator
        self.onOpenReader = onOpenReader
        self.onMigrate = onMigrate
    }

    var body: some View {
        List {
            if let manga = viewModel.manga {
                Section {
                    MangaDetailHeaderView(
                        manga: manga,
                        primaryCTATitle: viewModel.primaryCTATitle,
                        isCTAEnabled: viewModel.resumeChapter != nil,
                        isSynopsisExpanded: viewModel.isSynopsisExpanded,
                        assignedCategoryCount: viewModel.assignedCategoryIDs.count,
                        canOpenWebView: viewModel.webViewURL != nil && sourceCookieStore != nil,
                        onCoverTap: { viewModel.isShowingCoverPreview = true },
                        onPrimaryCTA: openResumeChapter,
                        onToggleFavorite: toggleFavorite,
                        onOpenCategories: { viewModel.isShowingCategorySheet = true },
                        onOpenWebView: { viewModel.openWebView() },
                        onToggleSynopsis: { viewModel.isSynopsisExpanded.toggle() }
                    )
                    .listRowSeparator(.hidden)
                }

                if manga.sourceID.hasPrefix("mihon.") {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.left.arrow.right.circle.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unmapped Mihon Import")
                                    .font(.caption.weight(.semibold))
                                Text("Migrate this entry to an installed Shiori extension to read and update chapters.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let onMigrate {
                                Button("Migrate") {
                                    onMigrate(viewModel.mangaID)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                } else if viewModel.isSourceDisabled {
                    Section {
                        HStack {
                            Label("Source disabled. Enable this extension to refresh chapters.", systemImage: "pause.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let onMigrate {
                                Button("Migrate") {
                                    onMigrate(viewModel.mangaID)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if let banner = viewModel.refreshBanner {
                    Section {
                        HStack {
                            Text(banner)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Dismiss") { viewModel.refreshBanner = nil }
                                .font(.caption)
                        }
                    }
                }

                Section("^[\(viewModel.chapters.count) chapter](inflect: true)") {
                    if viewModel.chapters.isEmpty {
                        ContentUnavailableView(
                            "No Chapters Found",
                            systemImage: "list.bullet",
                            description: Text("No chapters match the current filter.")
                        )
                    } else {
                        ForEach(viewModel.chapters) { chapter in
                            chapterRow(for: chapter)
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "Manga Not Found",
                    systemImage: "book.closed",
                    description: Text("This series is not currently available in your local database.")
                )
            }
        }
        .listStyle(.plain)
        .navigationTitle(viewModel.manga?.title ?? String(localized: "Manga Detail"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.canDownload {
                    Menu("Download", systemImage: "arrow.down.circle") {
                        Button("Download Next 5 Unread") {
                            Task { await viewModel.downloadNextUnread(count: 5) }
                        }
                        Button("Download Next 10 Unread") {
                            Task { await viewModel.downloadNextUnread(count: 10) }
                        }
                        Button("Download All Unread") {
                            Task { await viewModel.downloadNextUnread(count: nil) }
                        }
                    }
                }
                if let onMigrate {
                    Button("Migrate", systemImage: "arrow.left.arrow.right") {
                        onMigrate(viewModel.mangaID)
                    }
                    .accessibilityIdentifier("manga-detail-migrate-button")
                }
                if trackerRepository != nil && trackerSyncCoordinator != nil {
                    Button("Track", systemImage: "arrow.triangle.2.circlepath") {
                        viewModel.isShowingTrackingSheet = true
                    }
                }
                Button("Filter Chapters", systemImage: "line.3.horizontal.decrease.circle") {
                    viewModel.isShowingFilterSheet = true
                }
                Button(viewModel.isEditingSelection ? "Done" : "Select") {
                    viewModel.isEditingSelection.toggle()
                    if !viewModel.isEditingSelection {
                        viewModel.selectedChapterIDs.removeAll()
                    }
                }
            }

            if viewModel.isEditingSelection && !viewModel.selectedChapterIDs.isEmpty {
                ToolbarItemGroup(placement: .bottomBar) {
                    if viewModel.canDownload {
                        Button("Download") {
                            Task { await viewModel.downloadSelected() }
                        }
                    }
                    Button("Read") {
                        Task { await viewModel.markSelectedRead(true) }
                    }
                    Button("Unread") {
                        Task { await viewModel.markSelectedRead(false) }
                    }
                    Button("Bookmark") {
                        Task { await viewModel.bookmarkSelected(true) }
                    }
                }
            }
        }
        .sheet(isPresented: $viewModel.isShowingFilterSheet) {
            ChapterFilterSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isShowingCategorySheet) {
            CategoryAssignmentSheet(
                categories: viewModel.categories,
                initialSelection: viewModel.assignedCategoryIDs
            ) { selection in
                Task { await viewModel.saveCategoryAssignments(selection) }
            }
        }
        .sheet(isPresented: $viewModel.isShowingTrackingSheet) {
            if let trackerRepository, let trackerSyncCoordinator {
                TrackingSheetView(
                    mangaID: viewModel.mangaID,
                    mangaTitle: viewModel.manga?.title ?? "",
                    trackerRepository: trackerRepository,
                    coordinator: trackerSyncCoordinator
                )
            }
        }
        .fullScreenCover(isPresented: $viewModel.isShowingCoverPreview) {
            FullScreenCoverSheet(
                urlString: viewModel.manga?.thumbnailURL,
                title: viewModel.manga?.title ?? ""
            )
        }
        .sheet(isPresented: $viewModel.isShowingWebView) {
            if let url = viewModel.webViewURL,
               let sourceID = viewModel.manga?.sourceID,
               let cookieStore = sourceCookieStore {
                ChallengeWebViewSheet(
                    sourceID: sourceID,
                    initialURL: url,
                    cookieStore: cookieStore
                ) {
                    viewModel.isShowingWebView = false
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.challengeURL != nil },
            set: { if !$0 { viewModel.challengeURL = nil } }
        )) {
            if let url = viewModel.challengeURL,
               let sourceID = viewModel.manga?.sourceID,
               let cookieStore = sourceCookieStore {
                ChallengeWebViewSheet(
                    sourceID: sourceID,
                    initialURL: url,
                    cookieStore: cookieStore
                ) {
                    viewModel.challengeURL = nil
                    Task { await viewModel.refreshFromSource() }
                }
            }
        }
        .refreshable {
            await viewModel.refreshFromSource()
        }
        .alert(
            "Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button("OK", action: viewModel.dismissError)
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            viewModel.startObserving()
        }
        .task(id: viewModel.manga?.id) {
            await viewModel.refreshFromSourceIfEmpty()
        }
        .onDisappear {
            viewModel.stopObserving()
        }
    }

    private func chapterRow(for chapter: Chapter) -> some View {
        Button {
            handleChapterTap(chapter)
        } label: {
            HStack {
                if viewModel.isEditingSelection, let id = chapter.id {
                    Image(systemName: viewModel.selectedChapterIDs.contains(id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.tint)
                }
                ChapterRowView(
                    chapter: chapter,
                    queueItem: chapter.id.flatMap { viewModel.queueByChapterID[$0] },
                    onDownloadAction: viewModel.canDownload ? {
                        Task { await viewModel.handleDownloadAction(for: chapter) }
                    } : nil
                )
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(
                chapter.isRead ? "Mark Unread" : "Mark Read",
                systemImage: chapter.isRead ? "circle" : "checkmark.circle"
            ) {
                Task { await viewModel.setChapterRead(chapter, isRead: !chapter.isRead) }
            }
            .tint(chapter.isRead ? .orange : .green)

            Button("Read Previous", systemImage: "checkmark.circle.badge.questionmark") {
                Task { await viewModel.markPreviousAsRead(from: chapter) }
            }
            .tint(.blue)
        }
        .swipeActions(edge: .leading) {
            Button(
                chapter.isBookmarked ? "Unbookmark" : "Bookmark",
                systemImage: chapter.isBookmarked ? "bookmark.slash" : "bookmark"
            ) {
                Task { await viewModel.toggleChapterBookmark(chapter) }
            }
            .tint(.indigo)
        }
    }

    private func handleChapterTap(_ chapter: Chapter) {
        if viewModel.isEditingSelection, let id = chapter.id {
            if viewModel.selectedChapterIDs.contains(id) {
                viewModel.selectedChapterIDs.remove(id)
            } else {
                viewModel.selectedChapterIDs.insert(id)
            }
            return
        }
        openChapter(chapter)
    }

    private func openResumeChapter() {
        guard let chapter = viewModel.resumeChapter else { return }
        openChapter(chapter)
    }

    private func openChapter(_ chapter: Chapter) {
        guard let chapterID = chapter.id else { return }
        Task {
            await viewModel.recordChapterOpened(chapter)
        }
        let initialPage = (!chapter.isRead && chapter.lastPageRead > 0) ? chapter.lastPageRead : nil
        onOpenReader(viewModel.mangaID, chapterID, initialPage)
    }

    private func toggleFavorite() {
        Task {
            await viewModel.toggleFavorite()
        }
    }
}
