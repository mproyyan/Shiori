import Foundation
import Observation
import OSLog
import ShioriCore
import ShioriDownloads
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import ShioriReader
import ShioriSync

/// Root dependency container injected via SwiftUI environment.
@MainActor
@Observable
final class AppEnvironment {
    let settingsStore: any AppSettingsStore
    let mangaRepository: (any MangaRepository)?
    let chapterRepository: (any ChapterRepository)?
    let categoryRepository: (any CategoryRepository)?
    let historyRepository: (any HistoryRepository)?
    let sourceRepository: (any SourceRepository)?
    let migrationRepository: (any MigrationRepository)?
    let mangaMigrationService: MangaMigrationService?
    let databaseMaintenance: DatabaseMaintenance?
    let diagnosticsCollector: DiagnosticsCollector
    let downloadRepository: (any DownloadRepository)?
    let downloadFileStore: DownloadFileStore
    let storageGuard: StorageGuard
    let downloadCoordinator: DownloadCoordinator?
    let trackerRepository: (any TrackerRepository)?
    let trackerTokenStore: any TrackerTokenStore
    let backupService: BackupService?
    let trackerSyncCoordinator: TrackerSyncCoordinator?
    let libraryUpdater: LibraryUpdater?
    let extensionRepoRepository: (any ExtensionRepoRepository)?
    let installedExtensionRepository: (any InstalledExtensionRepository)?
    let extensionRepoService: ExtensionRepoService?
    let extensionInstaller: ExtensionInstaller?
    let sourceCookieStore: SourceCookieStore
    let webViewSessionManager: WebViewSessionManager
    let sourceRateLimiter: PerSourceRateLimiter
    let sourceHealthTracker: SourceHealthTracker
    let sourceHTTPSession: SourceHTTPSession
    let sourceClientRegistry: SourceClientRegistry?
    let extensionStoragePaths: ExtensionStoragePaths
    let pageSourceFactory: any PageSourceFactory
    let pageImagePipeline: PageImagePipeline
    let jsRuntimeManager: JSRuntimeManager
    let coverCache: CoverCache
    let databaseInitError: String?
    /// Invariant: Shiori ships with zero pre-bundled third-party content sources.
    let bundledSourceCount: Int
    private let isUITesting: Bool
    private var didPerformDeferredStartup = false

    init(
        settingsStore: any AppSettingsStore = UserDefaultsSettingsStore(),
        mangaRepository: (any MangaRepository)? = nil,
        chapterRepository: (any ChapterRepository)? = nil,
        categoryRepository: (any CategoryRepository)? = nil,
        historyRepository: (any HistoryRepository)? = nil,
        sourceRepository: (any SourceRepository)? = nil,
        migrationRepository: (any MigrationRepository)? = nil,
        mangaMigrationService: MangaMigrationService? = nil,
        databaseMaintenance: DatabaseMaintenance? = nil,
        diagnosticsCollector: DiagnosticsCollector = DiagnosticsCollector(),
        downloadRepository: (any DownloadRepository)? = nil,
        downloadFileStore: DownloadFileStore = DownloadFileStore(),
        storageGuard: StorageGuard = StorageGuard(),
        downloadCoordinator: DownloadCoordinator? = nil,
        trackerRepository: (any TrackerRepository)? = nil,
        trackerTokenStore: any TrackerTokenStore = InMemoryTrackerTokenStore(),
        backupService: BackupService? = nil,
        trackerSyncCoordinator: TrackerSyncCoordinator? = nil,
        libraryUpdater: LibraryUpdater? = nil,
        extensionRepoRepository: (any ExtensionRepoRepository)? = nil,
        installedExtensionRepository: (any InstalledExtensionRepository)? = nil,
        extensionRepoService: ExtensionRepoService? = nil,
        extensionInstaller: ExtensionInstaller? = nil,
        sourceCookieStore: SourceCookieStore = SourceCookieStore(),
        webViewSessionManager: WebViewSessionManager = WebViewSessionManager(useInMemory: true),
        sourceRateLimiter: PerSourceRateLimiter = PerSourceRateLimiter(),
        sourceHealthTracker: SourceHealthTracker = SourceHealthTracker(),
        sourceHTTPSession: SourceHTTPSession? = nil,
        sourceClientRegistry: SourceClientRegistry? = nil,
        extensionStoragePaths: ExtensionStoragePaths = .makeDefault(),
        pageSourceFactory: any PageSourceFactory = LocalFixturePageSourceFactory(),
        pageImagePipeline: PageImagePipeline = PageImagePipeline(),
        jsRuntimeManager: JSRuntimeManager = JSRuntimeManager(),
        coverCache: CoverCache = .shared,
        databaseInitError: String? = nil,
        bundledSourceCount: Int = 0,
        isUITesting: Bool = false
    ) {
        self.settingsStore = settingsStore
        self.mangaRepository = mangaRepository
        self.chapterRepository = chapterRepository
        self.categoryRepository = categoryRepository
        self.historyRepository = historyRepository
        self.sourceRepository = sourceRepository
        self.migrationRepository = migrationRepository
        self.mangaMigrationService = mangaMigrationService
        self.databaseMaintenance = databaseMaintenance
        self.diagnosticsCollector = diagnosticsCollector
        self.downloadRepository = downloadRepository
        self.downloadFileStore = downloadFileStore
        self.storageGuard = storageGuard
        self.downloadCoordinator = downloadCoordinator
        self.trackerRepository = trackerRepository
        self.trackerTokenStore = trackerTokenStore
        self.backupService = backupService
        self.trackerSyncCoordinator = trackerSyncCoordinator
        self.libraryUpdater = libraryUpdater
        self.extensionRepoRepository = extensionRepoRepository
        self.installedExtensionRepository = installedExtensionRepository
        self.extensionRepoService = extensionRepoService
        self.extensionInstaller = extensionInstaller
        self.sourceCookieStore = sourceCookieStore
        self.webViewSessionManager = webViewSessionManager
        self.sourceRateLimiter = sourceRateLimiter
        self.sourceHealthTracker = sourceHealthTracker
        self.sourceHTTPSession = sourceHTTPSession ?? SourceHTTPSession(
            cookieStore: sourceCookieStore,
            rateLimiter: sourceRateLimiter
        )
        self.sourceClientRegistry = sourceClientRegistry
        self.extensionStoragePaths = extensionStoragePaths
        self.pageSourceFactory = pageSourceFactory
        self.pageImagePipeline = pageImagePipeline
        self.jsRuntimeManager = jsRuntimeManager
        self.coverCache = coverCache
        self.databaseInitError = databaseInitError
        self.bundledSourceCount = bundledSourceCount
        self.isUITesting = isUITesting
    }

    /// Runs non-critical startup work after the first interactive frame renders.
    func performDeferredStartup() async {
        guard !didPerformDeferredStartup else { return }
        didPerformDeferredStartup = true
        await downloadCoordinator?.start()
        if !isUITesting {
            diagnosticsCollector.start()
        }
        _ = try? await databaseMaintenance?.pruneStalePreviews(olderThanDays: 30)
        ShioriLog.app.info("Deferred startup completed.")
    }

    /// Runs `PRAGMA optimize` when entering background at most once every 24 hours.
    func performBackgroundMaintenanceIfNeeded() {
        guard !isUITesting, let databaseMaintenance else { return }
        let defaults = UserDefaults.standard
        let key = "com.mproyyan.Shiori.lastPragmaOptimizeAt"
        let lastRun = defaults.double(forKey: key)
        let now = Date.now.timeIntervalSince1970
        guard now - lastRun >= 86_400 else { return }
        defaults.set(now, forKey: key)
        Task(priority: .utility) {
            try? await databaseMaintenance.runOptimize()
            ShioriLog.db.info("Background PRAGMA optimize completed.")
        }
    }

    /// Creates the live production environment backed by GRDB/SQLite (or in-memory when `-ui-testing-in-memory` is passed).
    static func makeLive(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppEnvironment {
        let useInMemory = arguments.contains("-ui-testing-in-memory")
        let settingsStore: any AppSettingsStore
        if useInMemory, let testDefaults = UserDefaults(suiteName: "com.mproyyan.Shiori.uitesting") {
            testDefaults.removePersistentDomain(forName: "com.mproyyan.Shiori.uitesting")
            settingsStore = UserDefaultsSettingsStore(userDefaults: testDefaults)
        } else {
            settingsStore = UserDefaultsSettingsStore()
        }

        do {
            let manager = try useInMemory
                ? DatabaseManager.makeInMemory()
                : DatabaseManager.makeOnDisk()
            let fixturesDir = useInMemory
                ? FileManager.default.temporaryDirectory.appending(path: "ShioriUITestFixtures-\(UUID().uuidString)")
                : nil
            let storagePaths: ExtensionStoragePaths
            if useInMemory {
                let root = FileManager.default.temporaryDirectory
                    .appending(path: "ShioriUITestExtensions-\(UUID().uuidString)", directoryHint: .isDirectory)
                storagePaths = ExtensionStoragePaths(
                    extensionsRoot: root.appending(path: "Extensions", directoryHint: .isDirectory),
                    indexCacheDirectory: root.appending(path: "IndexCache", directoryHint: .isDirectory),
                    kvStorageDirectory: root.appending(path: "Storage", directoryHint: .isDirectory)
                )
            } else {
                storagePaths = .makeDefault()
            }

            let cookieStore = useInMemory
                ? SourceCookieStore(
                    storageDirectory: FileManager.default.temporaryDirectory
                        .appending(path: "ShioriUITestCookies-\(UUID().uuidString)", directoryHint: .isDirectory)
                )
                : .makeDefault()
            let webViewSessionManager = WebViewSessionManager(useInMemory: useInMemory)
            cookieStore.addClearHandler { sourceID in
                Task { @MainActor in
                    await webViewSessionManager.clearSource(sourceID)
                }
            }
            let rateLimiter = PerSourceRateLimiter()
            let healthTracker = SourceHealthTracker()
            let sourceHTTPSession = SourceHTTPSession(
                cookieStore: cookieStore,
                rateLimiter: rateLimiter
            )
            let jsRuntimeManager = JSRuntimeManager(
                configuration: RuntimeConfiguration(
                    storageDirectory: storagePaths.kvStorageDirectory,
                    cookieStorageProvider: { sourceID in
                        cookieStore.cookieStorage(for: sourceID)
                    },
                    userAgentProvider: { sourceID in
                        cookieStore.userAgent(for: sourceID)
                    },
                    verifiedWebViewTransport: { sourceID, request in
                        try await webViewSessionManager.performRequest(
                            sourceID: sourceID,
                            request: request,
                            cookieStore: cookieStore
                        )
                    }
                )
            )
            let repoRepository = GRDBExtensionRepoRepository(databaseManager: manager)
            let installedRepository = GRDBInstalledExtensionRepository(databaseManager: manager)
            let repoService = ExtensionRepoService(
                repoRepository: repoRepository,
                installedRepository: installedRepository,
                storagePaths: storagePaths
            )
            let installer = ExtensionInstaller(
                installedRepository: installedRepository,
                runtimeManager: jsRuntimeManager,
                storagePaths: storagePaths,
                cookieStore: cookieStore
            )
            let clientRegistry = SourceClientRegistry(
                installer: installer,
                installedRepository: installedRepository,
                rateLimiter: rateLimiter,
                healthTracker: healthTracker
            )
            let localPageFactory = LocalFixturePageSourceFactory(
                outputDirectory: fixturesDir?.appending(path: "Pages", directoryHint: .isDirectory)
            )
            let compositePageFactory = CompositePageSourceFactory(
                localFactory: localPageFactory,
                clientRegistry: clientRegistry,
                httpSession: sourceHTTPSession
            )
            let downloadDir = useInMemory
                ? FileManager.default.temporaryDirectory
                    .appending(path: "ShioriUITestDownloads-\(UUID().uuidString)", directoryHint: .isDirectory)
                : nil
            let downloadFileStore = DownloadFileStore(rootDirectory: downloadDir)
            let storageGuard = StorageGuard()
            let downloadRepo = GRDBDownloadRepository(databaseManager: manager)
            let networkMonitor: any DownloadNetworkMonitoring = useInMemory
                ? StaticDownloadNetworkMonitor(initialStatus: .wifi)
                : SystemDownloadNetworkMonitor()
            let offlineFirstPageFactory = OfflineFirstPageSourceFactory(
                fallbackFactory: compositePageFactory,
                fileStore: downloadFileStore
            )
            let diagnosticsDir = useInMemory
                ? FileManager.default.temporaryDirectory
                    .appending(path: "ShioriUITestDiagnostics-\(UUID().uuidString)", directoryHint: .isDirectory)
                : nil
            let diagnosticsCollector = DiagnosticsCollector(storageDirectory: diagnosticsDir)
            let databaseMaintenance = DatabaseMaintenance(databaseManager: manager)

            let downloadCoordinator = DownloadCoordinator(
                downloadRepository: downloadRepo,
                fileStore: downloadFileStore,
                pageSourceFactory: compositePageFactory,
                settingsStore: settingsStore,
                storageGuard: storageGuard,
                networkMonitor: networkMonitor
            )

            let mangaRepo = GRDBMangaRepository(databaseManager: manager)
            let chapterRepo = GRDBChapterRepository(databaseManager: manager)
            let migrationRepo = GRDBMigrationRepository(databaseManager: manager)
            let migrationService = MangaMigrationService(
                migrationRepository: migrationRepo,
                mangaRepository: mangaRepo,
                chapterRepository: chapterRepo,
                clientRegistry: clientRegistry,
                deleteDownloadsAction: { sourceID, mangaID in
                    try await downloadCoordinator.deleteDownloadedManga(sourceID: sourceID, mangaID: mangaID)
                }
            )
            let trackerRepo = GRDBTrackerRepository(databaseManager: manager)
            let tokenStore: any TrackerTokenStore = useInMemory
                ? InMemoryTrackerTokenStore()
                : KeychainTrackerTokenStore()
            let aniListClient = AniListClient(tokenStore: tokenStore)
            let malClient = MALClient(
                tokenStore: tokenStore,
                clientIDProvider: { settingsStore.loadSettings().syncSettings.malClientID }
            )
            let kitsuClient = KitsuClient(tokenStore: tokenStore)
            let mangaUpdatesClient = MangaUpdatesClient(tokenStore: tokenStore)
            let trackerCoordinator = TrackerSyncCoordinator(
                trackerRepository: trackerRepo,
                tokenStore: tokenStore,
                clients: [
                    .anilist: aniListClient,
                    .myanimelist: malClient,
                    .kitsu: kitsuClient,
                    .mangaupdates: mangaUpdatesClient
                ],
                conflictPolicyProvider: { settingsStore.loadSettings().syncSettings.trackerConflictPolicy }
            )
            let backupsDir = useInMemory
                ? FileManager.default.temporaryDirectory
                    .appending(path: "ShioriUITestBackups-\(UUID().uuidString)", directoryHint: .isDirectory)
                : URL.documentsDirectory.appending(path: "Backups", directoryHint: .isDirectory)
            let backupService = BackupService(
                databaseManager: manager,
                settingsStore: settingsStore,
                backupsDirectory: backupsDir
            )
            let libraryUpdater = LibraryUpdater(
                databaseManager: manager,
                chapterRepository: chapterRepo,
                clientRegistry: clientRegistry
            )
            if useInMemory && arguments.contains("-ui-testing-seed-fixtures") {
                let importer = FixtureImporter(databaseManager: manager, fixturesDirectory: fixturesDir)
                Task {
                    _ = try? await importer.importSampleLibrary()
                }
            }

            return AppEnvironment(
                settingsStore: settingsStore,
                mangaRepository: mangaRepo,
                chapterRepository: chapterRepo,
                categoryRepository: GRDBCategoryRepository(databaseManager: manager),
                historyRepository: GRDBHistoryRepository(databaseManager: manager),
                sourceRepository: GRDBSourceRepository(databaseManager: manager),
                migrationRepository: migrationRepo,
                mangaMigrationService: migrationService,
                databaseMaintenance: databaseMaintenance,
                diagnosticsCollector: diagnosticsCollector,
                downloadRepository: downloadRepo,
                downloadFileStore: downloadFileStore,
                storageGuard: storageGuard,
                downloadCoordinator: downloadCoordinator,
                trackerRepository: trackerRepo,
                trackerTokenStore: tokenStore,
                backupService: backupService,
                trackerSyncCoordinator: trackerCoordinator,
                libraryUpdater: libraryUpdater,
                extensionRepoRepository: repoRepository,
                installedExtensionRepository: installedRepository,
                extensionRepoService: repoService,
                extensionInstaller: installer,
                sourceCookieStore: cookieStore,
                webViewSessionManager: webViewSessionManager,
                sourceRateLimiter: rateLimiter,
                sourceHealthTracker: healthTracker,
                sourceHTTPSession: sourceHTTPSession,
                sourceClientRegistry: clientRegistry,
                extensionStoragePaths: storagePaths,
                pageSourceFactory: offlineFirstPageFactory,
                pageImagePipeline: PageImagePipeline(),
                jsRuntimeManager: jsRuntimeManager,
                coverCache: .shared,
                databaseInitError: nil,
                bundledSourceCount: 0,
                isUITesting: useInMemory
            )
        } catch {
            return AppEnvironment(
                settingsStore: settingsStore,
                databaseInitError: error.localizedDescription,
                bundledSourceCount: 0
            )
        }
    }
}
