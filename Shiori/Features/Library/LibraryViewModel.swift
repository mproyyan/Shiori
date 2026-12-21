import Foundation
import Observation
import ShioriCore

/// MVVM ViewModel managing library observation, debounced FTS5 search, categories, filters, and display mode.
@MainActor
@Observable
final class LibraryViewModel {
    private let mangaRepository: any MangaRepository
    private let categoryRepository: any CategoryRepository
    private let settingsStore: any AppSettingsStore
    private let importSampleAction: (@Sendable () async throws -> Int)?

    var items: [LibraryMangaSummary] = []
    var categories: [ShioriCore.Category] = []
    var selectedCategoryID: Int64?
    var searchText: String = ""
    var filters: Set<LibraryFilterOption> = []
    var sortOption: LibrarySortOption = .alphabetical
    var sortDirection: SortDirection = .ascending
    var displayMode: LibraryDisplayMode
    var isSearchingAcrossAllCategories = false
    var isImporting = false
    var isShowingFilterSheet = false
    var errorMessage: String?

    @ObservationIgnored private var libraryTask: Task<Void, Never>?
    @ObservationIgnored private var categoriesTask: Task<Void, Never>?
    @ObservationIgnored private var searchDebounceTask: Task<Void, Never>?

    var activeQuery: LibraryQuery {
        LibraryQuery(
            searchText: searchText,
            categoryID: (isSearchingAcrossAllCategories && !searchText.isEmpty) ? nil : selectedCategoryID,
            filters: filters,
            sortOption: sortOption,
            sortDirection: sortDirection
        )
    }

    var isSearchActive: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasActiveFilters: Bool {
        !filters.isEmpty
    }

    init(
        mangaRepository: any MangaRepository,
        categoryRepository: any CategoryRepository,
        settingsStore: any AppSettingsStore,
        importSampleAction: (@Sendable () async throws -> Int)? = nil
    ) {
        self.mangaRepository = mangaRepository
        self.categoryRepository = categoryRepository
        self.settingsStore = settingsStore
        self.importSampleAction = importSampleAction
        self.displayMode = settingsStore.loadSettings().libraryDisplayMode
    }

    func startObserving() {
        startObservingCategories()
        restartLibraryObservation()
    }

    func stopObserving() {
        libraryTask?.cancel()
        categoriesTask?.cancel()
        searchDebounceTask?.cancel()
    }

    func handleSearchTextChanged() {
        searchDebounceTask?.cancel()
        searchDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            restartLibraryObservation()
        }
    }

    func selectCategory(_ categoryID: Int64?) {
        selectedCategoryID = categoryID
        restartLibraryObservation()
    }

    func setDisplayMode(_ mode: LibraryDisplayMode) {
        displayMode = mode
        var settings = settingsStore.loadSettings()
        settings.libraryDisplayMode = mode
        settingsStore.saveSettings(settings)
    }

    func toggleFilter(_ filter: LibraryFilterOption) {
        if filters.contains(filter) {
            filters.remove(filter)
        } else {
            filters.insert(filter)
        }
        restartLibraryObservation()
    }

    func setSort(option: LibrarySortOption, direction: SortDirection) {
        sortOption = option
        sortDirection = direction
        restartLibraryObservation()
    }

    func clearFilters() {
        filters.removeAll()
        restartLibraryObservation()
    }

    func importSampleLibrary() async {
        guard let importSampleAction, !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            _ = try await importSampleAction()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func startObservingCategories() {
        categoriesTask?.cancel()
        categoriesTask = Task {
            do {
                for try await batch in categoryRepository.observeCategories() {
                    guard !Task.isCancelled else { return }
                    categories = batch
                    if let selected = selectedCategoryID, !batch.contains(where: { $0.id == selected }) {
                        selectedCategoryID = nil
                        restartLibraryObservation()
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func restartLibraryObservation() {
        libraryTask?.cancel()
        let query = activeQuery
        libraryTask = Task {
            do {
                for try await batch in mangaRepository.observeLibrary(query: query) {
                    guard !Task.isCancelled else { return }
                    items = batch
                }
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
