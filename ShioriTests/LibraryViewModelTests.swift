import ShioriCore
import Testing
@testable import Shiori

@MainActor
@Suite("LibraryViewModel")
struct LibraryViewModelTests {
    @Test("Persists display mode changes via AppSettingsStore")
    func displayModePersistence() {
        let settings = InMemorySettingsStore()
        let vm = LibraryViewModel(
            mangaRepository: InMemoryMangaRepository(),
            categoryRepository: InMemoryCategoryRepository(),
            settingsStore: settings
        )

        #expect(vm.displayMode == .compactGrid)
        vm.setDisplayMode(.list)
        #expect(vm.displayMode == .list)
        #expect(settings.loadSettings().libraryDisplayMode == .list)
    }

    @Test("Toggles filters and scopes search across all categories when enabled")
    func filterAndSearchScope() {
        let vm = LibraryViewModel(
            mangaRepository: InMemoryMangaRepository(),
            categoryRepository: InMemoryCategoryRepository(),
            settingsStore: InMemorySettingsStore()
        )

        vm.selectCategory(3)
        vm.searchText = "lantern"
        #expect(vm.activeQuery.categoryID == 3)

        vm.isSearchingAcrossAllCategories = true
        #expect(vm.activeQuery.categoryID == nil)

        vm.toggleFilter(.unread)
        #expect(vm.hasActiveFilters)
        vm.toggleFilter(.unread)
        #expect(!vm.hasActiveFilters)
    }

    @Test("Loads observed library entries and invokes sample import action")
    func observeAndImport() async {
        let mangaRepo = InMemoryMangaRepository()
        _ = await mangaRepo.seed(Manga(id: 1, sourceID: "fixture", url: "/1", title: "Alpha", isFavorite: true))

        let vm = LibraryViewModel(
            mangaRepository: mangaRepo,
            categoryRepository: InMemoryCategoryRepository(),
            settingsStore: InMemorySettingsStore(),
            importSampleAction: { 6 }
        )

        vm.startObserving()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(vm.items.map(\.title) == ["Alpha"])

        await vm.importSampleLibrary()
        #expect(vm.isImporting == false)
        #expect(vm.errorMessage == nil)
        vm.stopObserving()
    }
}
