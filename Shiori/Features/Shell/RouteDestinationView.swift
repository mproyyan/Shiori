import SwiftUI

/// Destination resolver mapping every `AppRoute` to its screen or placeholder.
struct RouteDestinationView: View {
    let route: AppRoute
    @Environment(\.appEnvironment) private var environment
    @Environment(NavigationCoordinator.self) private var coordinator: NavigationCoordinator?

    var body: some View {
        switch route {
        case .mangaDetail(let mangaID):
            if let environment,
               let mangaRepo = environment.mangaRepository,
               let chapterRepo = environment.chapterRepository,
               let categoryRepo = environment.categoryRepository,
               let historyRepo = environment.historyRepository {
                MangaDetailView(
                    mangaID: mangaID,
                    mangaRepository: mangaRepo,
                    chapterRepository: chapterRepo,
                    categoryRepository: categoryRepo,
                    historyRepository: historyRepo,
                    sourceClientRegistry: environment.sourceClientRegistry,
                    sourceCookieStore: environment.sourceCookieStore,
                    sourceRepository: environment.sourceRepository,
                    trackerRepository: environment.trackerRepository,
                    trackerSyncCoordinator: environment.trackerSyncCoordinator,
                    downloadRepository: environment.downloadRepository,
                    downloadCoordinator: environment.downloadCoordinator,
                    onOpenReader: { mID, chID, initialPage in
                        coordinator?.openReader(mangaID: mID, chapterID: chID, initialPage: initialPage)
                    },
                    onMigrate: { mID in
                        coordinator?.push(.migrateSearch(mangaID: mID))
                    }
                )
            } else {
                placeholderView
            }

        case .sourceCatalog(let sourceID):
            if let environment,
               let sourceRepo = environment.sourceRepository,
               let mangaRepo = environment.mangaRepository,
               let clientRegistry = environment.sourceClientRegistry {
                SourceCatalogView(
                    sourceID: sourceID,
                    sourceRepository: sourceRepo,
                    mangaRepository: mangaRepo,
                    clientRegistry: clientRegistry,
                    cookieStore: environment.sourceCookieStore,
                    onSelectManga: { mangaID in
                        coordinator?.push(.mangaDetail(mangaID: mangaID))
                    }
                )
            } else {
                placeholderView
            }

        case .globalSearch(let initialQuery):
            if let environment,
               let sourceRepo = environment.sourceRepository,
               let mangaRepo = environment.mangaRepository,
               let clientRegistry = environment.sourceClientRegistry {
                GlobalSearchView(
                    initialQuery: initialQuery,
                    sourceRepository: sourceRepo,
                    mangaRepository: mangaRepo,
                    clientRegistry: clientRegistry,
                    cookieStore: environment.sourceCookieStore,
                    onSelectManga: { mangaID in
                        coordinator?.push(.mangaDetail(mangaID: mangaID))
                    },
                    onOpenSource: { sourceID in
                        coordinator?.push(.sourceCatalog(sourceID: sourceID))
                    }
                )
            } else {
                placeholderView
            }

        case .migrateSource(let sourceID):
            if let environment,
               let migrationRepo = environment.migrationRepository,
               let sourceRepo = environment.sourceRepository {
                MigrateSourceMangaView(
                    sourceID: sourceID,
                    migrationRepository: migrationRepo,
                    sourceRepository: sourceRepo,
                    onSelectManga: { mangaID in
                        coordinator?.push(.migrateSearch(mangaID: mangaID))
                    }
                )
            } else {
                placeholderView
            }

        case .migrateSearch(let mangaID):
            if let environment,
               let mangaRepo = environment.mangaRepository,
               let sourceRepo = environment.sourceRepository,
               let clientRegistry = environment.sourceClientRegistry,
               let migrationService = environment.mangaMigrationService {
                MigrateSearchView(
                    sourceMangaID: mangaID,
                    mangaRepository: mangaRepo,
                    sourceRepository: sourceRepo,
                    clientRegistry: clientRegistry,
                    migrationService: migrationService,
                    cookieStore: environment.sourceCookieStore,
                    onOpenMigratedManga: { targetID in
                        coordinator?.push(.mangaDetail(mangaID: targetID))
                    }
                )
            } else {
                placeholderView
            }

        case .categoriesManager:
            if let categoryRepo = environment?.categoryRepository {
                CategoriesManagerView(categoryRepository: categoryRepo)
            } else {
                placeholderView
            }

        case .duplicateFinder:
            if let environment,
               let mangaRepo = environment.mangaRepository,
               let chapterRepo = environment.chapterRepository,
               let trackerRepo = environment.trackerRepository {
                DuplicateFinderView(
                    mangaRepository: mangaRepo,
                    chapterRepository: chapterRepo,
                    trackerRepository: trackerRepo,
                    onOpenManga: { mangaID in
                        coordinator?.push(.mangaDetail(mangaID: mangaID))
                    }
                )
            } else {
                placeholderView
            }

        case .backupSettings:
            if let environment, let backupService = environment.backupService {
                BackupRestoreView(
                    backupService: backupService,
                    settingsStore: environment.settingsStore
                )
            } else {
                placeholderView
            }

        case .trackingSettings:
            if let environment,
               let trackerRepo = environment.trackerRepository,
               let trackerCoordinator = environment.trackerSyncCoordinator {
                TrackingSettingsView(
                    trackerRepository: trackerRepo,
                    coordinator: trackerCoordinator,
                    settingsStore: environment.settingsStore
                )
            } else {
                placeholderView
            }

        case .downloadQueue:
            if let environment,
               let downloadRepo = environment.downloadRepository,
               let downloadCoordinator = environment.downloadCoordinator {
                DownloadsQueueView(
                    downloadRepository: downloadRepo,
                    downloadCoordinator: downloadCoordinator,
                    settingsStore: environment.settingsStore,
                    onOpenStorage: {
                        coordinator?.push(.downloadStorage)
                    }
                )
            } else {
                placeholderView
            }

        case .downloadStorage:
            if let environment,
               let downloadRepo = environment.downloadRepository,
               let downloadCoordinator = environment.downloadCoordinator {
                DownloadStorageView(
                    downloadRepository: downloadRepo,
                    downloadCoordinator: downloadCoordinator,
                    fileStore: environment.downloadFileStore,
                    storageGuard: environment.storageGuard,
                    settingsStore: environment.settingsStore
                )
            } else {
                placeholderView
            }

        case .extensionRepos:
            if let repoRepository = environment?.extensionRepoRepository,
               let repoService = environment?.extensionRepoService,
               let installer = environment?.extensionInstaller {
                ExtensionReposView(
                    repoRepository: repoRepository,
                    repoService: repoService,
                    installer: installer
                )
            } else {
                placeholderView
            }

        case .extensionDetail(let extensionID):
            if let environment,
               let installedRepo = environment.installedExtensionRepository,
               let repoRepository = environment.extensionRepoRepository,
               let repoService = environment.extensionRepoService,
               let installer = environment.extensionInstaller {
                ExtensionDetailView(
                    extensionID: extensionID,
                    installedRepository: installedRepo,
                    repoRepository: repoRepository,
                    repoService: repoService,
                    installer: installer,
                    runtimeManager: environment.jsRuntimeManager,
                    storagePaths: environment.extensionStoragePaths,
                    clientRegistry: environment.sourceClientRegistry,
                    sourceCookieStore: environment.sourceCookieStore
                )
            } else {
                placeholderView
            }

        case .diagnostics:
            if let environment {
                DiagnosticsView(
                    databaseMaintenance: environment.databaseMaintenance,
                    installedExtensionRepository: environment.installedExtensionRepository,
                    sourceHealthTracker: environment.sourceHealthTracker,
                    coverCache: environment.coverCache,
                    pageImagePipeline: environment.pageImagePipeline,
                    downloadFileStore: environment.downloadFileStore,
                    diagnosticsCollector: environment.diagnosticsCollector
                )
            } else {
                placeholderView
            }

        default:
            placeholderView
        }
    }

    private var placeholderView: some View {
        ContentUnavailableView(
            route.title,
            systemImage: "square.stack.3d.up",
            description: Text("This destination is wired into navigation and will be implemented in a later milestone.")
        )
        .navigationTitle(route.title)
    }
}
