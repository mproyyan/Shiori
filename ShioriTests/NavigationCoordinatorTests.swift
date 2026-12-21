import Testing
@testable import Shiori

@MainActor
@Suite("NavigationCoordinator")
struct NavigationCoordinatorTests {
    @Test("Initializes on Library tab with empty stacks and no reader cover")
    func initialState() {
        let coordinator = NavigationCoordinator()
        #expect(coordinator.selectedTab == .library)
        for tab in AppTab.allCases {
            #expect(coordinator.path(for: tab).isEmpty)
        }
        #expect(coordinator.activeReaderItem == nil)
    }

    @Test("Maintains independent navigation stacks per tab")
    func independentTabStacks() {
        let coordinator = NavigationCoordinator(initialTab: .library)
        coordinator.push(.mangaDetail(mangaID: 1))
        coordinator.push(.categoriesManager, in: .more)
        coordinator.push(.extensionRepos, in: .browse)
        coordinator.push(.globalSearch(initialQuery: "shiori"), in: .browse)

        #expect(coordinator.path(for: .library) == [.mangaDetail(mangaID: 1)])
        #expect(coordinator.path(for: .more) == [.categoriesManager])
        #expect(coordinator.path(for: .browse) == [.extensionRepos, .globalSearch(initialQuery: "shiori")])
        #expect(coordinator.path(for: .updates).isEmpty)
        #expect(coordinator.path(for: .history).isEmpty)

        coordinator.pop(in: .browse)
        #expect(coordinator.path(for: .browse) == [.extensionRepos])

        coordinator.popToRoot(in: .browse)
        #expect(coordinator.path(for: .browse).isEmpty)
        #expect(coordinator.path(for: .library) == [.mangaDetail(mangaID: 1)])
    }

    @Test("Opens and dismisses full-screen reader presentation item")
    func readerPresentationLifecycle() {
        let coordinator = NavigationCoordinator()
        coordinator.openReader(mangaID: 10, chapterID: 205, initialPage: 4)

        let item = coordinator.activeReaderItem
        #expect(item?.mangaID == 10)
        #expect(item?.chapterID == 205)
        #expect(item?.initialPage == 4)
        #expect(item?.id == 205)

        coordinator.dismissReader()
        #expect(coordinator.activeReaderItem == nil)
    }

    @Test("Every AppRoute exposes a non-empty localized title")
    func allRouteTitlesPresent() {
        let routes: [AppRoute] = [
            .mangaDetail(mangaID: 1),
            .sourceCatalog(sourceID: "en.demo"),
            .globalSearch(initialQuery: "test"),
            .extensionDetail(extensionID: "en.demo"),
            .extensionRepos,
            .downloadQueue,
            .downloadStorage,
            .categoriesManager,
            .duplicateFinder,
            .backupSettings,
            .trackingSettings,
            .localFilesManager,
            .diagnostics
        ]

        for route in routes {
            #expect(!route.title.isEmpty)
        }
    }
}
