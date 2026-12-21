import Foundation
import Observation
import ShioriCore
import ShioriExtensions

/// ViewModel managing single-source Popular/Latest/Search feeds, pagination deduplication, and dynamic filters.
@MainActor
@Observable
final class SourceCatalogViewModel {
    let sourceID: String
    private(set) var source: MangaSource?
    private(set) var entries: [RemoteMangaDTO] = []
    private(set) var libraryURLs: Set<String> = []
    private(set) var filterDefinitions: [FilterDefinition] = []
    private(set) var paginationState: PaginationState = .idle
    private(set) var currentPage = 0

    var mode: CatalogMode = .popular
    var searchText = ""
    var filterValues: [FilterValue] = []
    var isGridMode = true
    var isShowingFilterSheet = false
    var challengeURL: URL?
    var errorMessage: String?

    private var seenURLs: Set<String> = []
    private let sourceRepository: any SourceRepository
    private let mangaRepository: any MangaRepository
    private let clientRegistry: SourceClientRegistry
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        sourceID: String,
        sourceRepository: any SourceRepository,
        mangaRepository: any MangaRepository,
        clientRegistry: SourceClientRegistry
    ) {
        self.sourceID = sourceID
        self.sourceRepository = sourceRepository
        self.mangaRepository = mangaRepository
        self.clientRegistry = clientRegistry
    }

    var availableModes: [CatalogMode] {
        if source?.supportsLatest == false {
            return [.popular, .search]
        }
        return CatalogMode.allCases
    }

    var coverHeaders: [String: String]? {
        guard let baseURL = source?.baseURL, !baseURL.isEmpty else { return nil }
        return ["Referer": baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"]
    }

    func loadInitial() async {
        source = try? await sourceRepository.fetchSource(id: sourceID)
        await loadLibraryURLs()
        if filterDefinitions.isEmpty,
           let client = try? await clientRegistry.client(for: sourceID),
           let defs = try? await client.getFilterList() {
            filterDefinitions = defs
        }
        await reloadFirstPage()
    }

    func switchMode(_ newMode: CatalogMode) async {
        guard mode != newMode else { return }
        mode = newMode
        if newMode == .search && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filterValues.isEmpty {
            loadTask?.cancel()
            entries = []
            seenURLs = []
            currentPage = 0
            paginationState = .idle
            return
        }
        await reloadFirstPage()
    }

    func submitSearch() async {
        mode = .search
        await reloadFirstPage()
    }

    func applyFilters(_ values: [FilterValue]) async {
        filterValues = values
        mode = .search
        await reloadFirstPage()
    }

    func reloadFirstPage() async {
        loadTask?.cancel()
        entries = []
        seenURLs = []
        currentPage = 0
        await fetchPage(1, isFirstPage: true)
    }

    func loadNextPageIfNeeded(currentIndex: Int) async {
        guard case .loaded(let hasNextPage) = paginationState,
              hasNextPage,
              currentIndex >= max(0, entries.count - 6) else {
            return
        }
        await fetchPage(currentPage + 1, isFirstPage: false)
    }

    func retryFailedPage() async {
        if case .failed(_, let failedPage) = paginationState {
            await fetchPage(failedPage, isFirstPage: failedPage == 1)
        } else {
            await reloadFirstPage()
        }
    }

    func selectManga(_ dto: RemoteMangaDTO) async -> Int64? {
        let preview = Manga(
            sourceID: sourceID,
            url: dto.url,
            title: dto.title,
            altTitles: dto.altTitles ?? [],
            author: dto.author,
            artist: dto.artist,
            description: dto.description,
            genres: dto.genres ?? [],
            status: dto.status?.domainStatus ?? .unknown,
            thumbnailURL: dto.thumbnailURL,
            isFavorite: false,
            lastViewedAt: .now
        )
        do {
            let saved = try await mangaRepository.upsertManga(preview)
            return saved.id
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func isInLibrary(_ dto: RemoteMangaDTO) -> Bool {
        libraryURLs.contains(dto.url)
    }

    func dismissError() {
        errorMessage = nil
    }

    private func fetchPage(_ page: Int, isFirstPage: Bool) async {
        paginationState = isFirstPage ? .loadingFirstPage : .loadingNextPage

        let activeMode = mode
        let activeQuery = searchText
        let activeFilters = filterValues

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let client = try await clientRegistry.client(for: sourceID)
                let result: MangaPageDTO
                switch activeMode {
                case .popular:
                    result = try await client.getPopularManga(page: page)
                case .latest:
                    result = try await client.getLatestUpdates(page: page)
                case .search:
                    result = try await client.searchManga(
                        query: activeQuery,
                        page: page,
                        filters: activeFilters
                    )
                }

                guard !Task.isCancelled else { return }
                self.appendDeduplicated(result.entries)
                self.currentPage = page
                self.paginationState = .loaded(hasNextPage: result.hasNextPage)
            } catch is CancellationError {
                return
            } catch let error as SourceError {
                guard !Task.isCancelled else { return }
                self.paginationState = .failed(error, failedPage: page)
            } catch {
                guard !Task.isCancelled else { return }
                self.paginationState = .failed(SourceErrorClassifier.classify(error), failedPage: page)
            }
        }
        loadTask = task
        await task.value
    }

    private func appendDeduplicated(_ incoming: [RemoteMangaDTO]) {
        for item in incoming where seenURLs.insert(item.url).inserted {
            entries.append(item)
        }
    }

    private func loadLibraryURLs() async {
        do {
            for try await summaries in mangaRepository.observeLibrary(query: LibraryQuery()) {
                var urls: Set<String> = []
                for summary in summaries where summary.sourceID == sourceID {
                    if let manga = try? await mangaRepository.fetchManga(id: summary.id) {
                        urls.insert(manga.url)
                    }
                }
                libraryURLs = urls
                break
            }
        } catch {
            // Non-fatal; catalog browsing continues without library checkmarks.
        }
    }
}
