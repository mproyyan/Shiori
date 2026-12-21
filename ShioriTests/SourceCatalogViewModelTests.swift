import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

@MainActor
@Suite("SourceCatalogViewModel")
struct SourceCatalogViewModelTests {
    @Test("Paginates, deduplicates overlapping URLs, applies filters, and upserts preview non-destructively")
    func paginationDedupAndPreviewUpsert() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriCatTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = ExtensionStoragePaths(
            extensionsRoot: root.appending(path: "Ext"),
            indexCacheDirectory: root.appending(path: "Cache"),
            kvStorageDirectory: root.appending(path: "KV")
        )
        try paths.prepareDirectories()

        let db = try DatabaseManager.makeInMemory()
        let sourceRepo = GRDBSourceRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))

        let script = """
        globalThis.ShioriExtension = {
          getPopularManga: (page) => {
            if (page === 1) {
              return {
                hasNextPage: true,
                entries: [
                  { url: "/m/1", title: "One" },
                  { url: "/m/2", title: "Two" }
                ]
              };
            }
            return {
              hasNextPage: false,
              entries: [
                { url: "/m/2", title: "Two Duplicate" },
                { url: "/m/3", title: "Three" }
              ]
            };
          },
          getLatestUpdates: () => ({ hasNextPage: false, entries: [{ url: "/m/latest", title: "Latest" }] }),
          searchManga: (q, page, filters) => ({
            hasNextPage: false,
            entries: [{ url: "/m/search", title: "Found:" + q + ":" + filters.length }]
          }),
          getFilterList: () => [{ type: "checkbox", key: "completed", name: "Completed", defaultValue: false }]
        };
        """
        let extID = "en.catmock"
        let dir = paths.extensionDirectory(for: extID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(script.utf8).write(to: dir.appending(path: "index.js"))
        let manifest = ExtensionManifestDTO(
            id: extID, name: "Cat Mock", versionName: "1.0.0", versionCode: 10000,
            apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
            supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://cat.test",
            authors: ["t"], changelog: "init"
        )
        try JSONEncoder().encode(manifest).write(to: dir.appending(path: "manifest.json"))
        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: extID, name: "Cat Mock", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", lang: "en", baseURL: "https://cat.test", supportsLatest: true,
                sha256: String(repeating: "a", count: 64), bundleRelativePath: paths.relativeBundlePath(for: extID)
            ),
            syncSource: true
        )

        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths)
        let registry = SourceClientRegistry(
            installer: installer,
            installedRepository: extRepo,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0)
        )
        let vm = SourceCatalogViewModel(
            sourceID: extID,
            sourceRepository: sourceRepo,
            mangaRepository: mangaRepo,
            clientRegistry: registry
        )

        await vm.loadInitial()
        #expect(vm.entries.map(\.url) == ["/m/1", "/m/2"])
        #expect(vm.filterDefinitions.count == 1)
        #expect(vm.paginationState == .loaded(hasNextPage: true))

        await vm.loadNextPageIfNeeded(currentIndex: 1)
        #expect(vm.entries.map(\.url) == ["/m/1", "/m/2", "/m/3"])
        #expect(vm.paginationState == .loaded(hasNextPage: false))

        vm.searchText = "shiori"
        await vm.applyFilters([.checkbox(key: "completed", value: true)])
        #expect(vm.entries.first?.title == "Found:shiori:1")

        let mangaID = try #require(await vm.selectManga(vm.entries[0]))
        let saved = try await mangaRepo.fetchManga(id: mangaID)
        #expect(saved?.isFavorite == false)

        await runtime.unload(extensionID: extID)
    }
}
