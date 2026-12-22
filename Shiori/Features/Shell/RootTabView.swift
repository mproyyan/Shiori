import SwiftUI

/// Adaptive 5-tab root shell with independent `NavigationStack` hierarchies per tab.
struct RootTabView: View {
    @State private var coordinator = NavigationCoordinator()
    @Environment(\.appEnvironment) private var environment

    var body: some View {
        TabView(selection: $coordinator.selectedTab) {
            Tab(AppTab.library.title, systemImage: AppTab.library.systemImage, value: AppTab.library) {
                NavigationStack(path: $coordinator.libraryPath) {
                    libraryRoot
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.library.accessibilityIdentifier)

            Tab(AppTab.updates.title, systemImage: AppTab.updates.systemImage, value: AppTab.updates) {
                NavigationStack(path: $coordinator.updatesPath) {
                    updatesRoot
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.updates.accessibilityIdentifier)

            Tab(AppTab.history.title, systemImage: AppTab.history.systemImage, value: AppTab.history) {
                NavigationStack(path: $coordinator.historyPath) {
                    historyRoot
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.history.accessibilityIdentifier)

            Tab(AppTab.browse.title, systemImage: AppTab.browse.systemImage, value: AppTab.browse) {
                NavigationStack(path: $coordinator.browsePath) {
                    browseRoot
                        .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.browse.accessibilityIdentifier)

            Tab(AppTab.more.title, systemImage: AppTab.more.systemImage, value: AppTab.more) {
                NavigationStack(path: $coordinator.morePath) {
                    MoreView(
                        onNavigate: { route in coordinator.push(route, in: .more) }
                    )
                    .navigationDestination(for: AppRoute.self, destination: RouteDestinationView.init)
                }
            }
            .accessibilityIdentifier(AppTab.more.accessibilityIdentifier)
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(coordinator)
        .task(priority: .utility) {
            await environment?.performDeferredStartup()
        }
        .fullScreenCover(item: $coordinator.activeReaderItem) { item in
            if let environment,
               let mangaRepo = environment.mangaRepository,
               let chapterRepo = environment.chapterRepository,
               let historyRepo = environment.historyRepository {
                ReaderContainerView(
                    item: item,
                    mangaRepository: mangaRepo,
                    chapterRepository: chapterRepo,
                    historyRepository: historyRepo,
                    settingsStore: environment.settingsStore,
                    pageSourceFactory: environment.pageSourceFactory,
                    pageImagePipeline: environment.pageImagePipeline,
                    trackerSyncCoordinator: environment.trackerSyncCoordinator,
                    downloadCoordinator: environment.downloadCoordinator
                )
            } else {
                ReaderPlaceholderView(item: item)
            }
        }
    }

    @ViewBuilder
    private var updatesRoot: some View {
        if let environment,
           let trackerRepo = environment.trackerRepository,
           let chapterRepo = environment.chapterRepository {
            UpdatesView(
                trackerRepository: trackerRepo,
                chapterRepository: chapterRepo,
                libraryUpdater: environment.libraryUpdater,
                settingsStore: environment.settingsStore,
                onSelectManga: { mangaID in
                    coordinator.push(.mangaDetail(mangaID: mangaID), in: .updates)
                },
                onOpenChapter: { mangaID, chapterID in
                    coordinator.openReader(mangaID: mangaID, chapterID: chapterID)
                }
            )
        } else {
            TabPlaceholderView(tab: .updates)
        }
    }

    @ViewBuilder
    private var libraryRoot: some View {
        if let environment,
           let mangaRepo = environment.mangaRepository,
           let categoryRepo = environment.categoryRepository {
            LibraryView(
                mangaRepository: mangaRepo,
                categoryRepository: categoryRepo,
                settingsStore: environment.settingsStore,
                onSelectManga: { mangaID in
                    coordinator.push(.mangaDetail(mangaID: mangaID), in: .library)
                },
                onBrowseSources: {
                    coordinator.selectedTab = .browse
                }
            )
        } else {
            TabPlaceholderView(tab: .library)
        }
    }

    @ViewBuilder
    private var browseRoot: some View {
        if let environment,
           let sourceRepo = environment.sourceRepository,
           let mangaRepo = environment.mangaRepository,
           let installedRepo = environment.installedExtensionRepository,
           let migrationRepo = environment.migrationRepository,
           let repoService = environment.extensionRepoService,
           let installer = environment.extensionInstaller,
           let clientRegistry = environment.sourceClientRegistry {
            BrowseView(
                sourceRepository: sourceRepo,
                mangaRepository: mangaRepo,
                installedRepository: installedRepo,
                migrationRepository: migrationRepo,
                repoService: repoService,
                installer: installer,
                clientRegistry: clientRegistry,
                cookieStore: environment.sourceCookieStore,
                onSelectSource: { sourceID in
                    coordinator.push(.sourceCatalog(sourceID: sourceID), in: .browse)
                },
                onSelectManga: { mangaID in
                    coordinator.push(.mangaDetail(mangaID: mangaID), in: .browse)
                },
                onSelectExtension: { extensionID in
                    coordinator.push(.extensionDetail(extensionID: extensionID), in: .browse)
                },
                onSelectMigrateSource: { sourceID in
                    coordinator.push(.migrateSource(sourceID: sourceID), in: .browse)
                },
                onOpenRepos: {
                    coordinator.push(.extensionRepos, in: .browse)
                },
                onOpenGlobalSearch: {
                    coordinator.push(.globalSearch(initialQuery: ""), in: .browse)
                }
            )
        } else {
            TabPlaceholderView(tab: .browse)
        }
    }

    @ViewBuilder
    private var historyRoot: some View {
        if let historyRepo = environment?.historyRepository {
            HistoryView(
                historyRepository: historyRepo,
                onSelectManga: { mangaID in
                    coordinator.push(.mangaDetail(mangaID: mangaID), in: .history)
                },
                onResumeChapter: { mangaID, chapterID in
                    coordinator.openReader(mangaID: mangaID, chapterID: chapterID)
                }
            )
        } else {
            TabPlaceholderView(tab: .history)
        }
    }
}

#Preview {
    RootTabView()
        .environment(\.appEnvironment, AppEnvironment.makeLive(arguments: ["-ui-testing-in-memory"]))
}
