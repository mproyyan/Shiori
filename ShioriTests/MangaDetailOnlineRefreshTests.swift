import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

@MainActor
@Suite("MangaDetail Online Refresh")
struct MangaDetailOnlineRefreshTests {
    @Test("Merges remote chapters non-destructively while preserving read, bookmark, and progress flags")
    func onlineRefreshPreservesProgress() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriMDOnline-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = ExtensionStoragePaths(
            extensionsRoot: root.appending(path: "Ext"),
            indexCacheDirectory: root.appending(path: "Cache"),
            kvStorageDirectory: root.appending(path: "KV")
        )
        try paths.prepareDirectories()

        let db = try DatabaseManager.makeInMemory()
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let chapterRepo = GRDBChapterRepository(databaseManager: db)
        let categoryRepo = GRDBCategoryRepository(databaseManager: db)
        let historyRepo = GRDBHistoryRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))

        let extID = "en.mdrefresh"
        let dir = paths.extensionDirectory(for: extID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = """
        globalThis.ShioriExtension = {
          getMangaDetails: (url) => ({
            url: url,
            title: "Updated Title",
            author: "New Author",
            status: "ongoing"
          }),
          getChapterList: () => ([
            { url: "/ch/2", name: "Chapter 2", chapterNumber: 2 },
            { url: "/ch/1", name: "Chapter 1 Renamed", chapterNumber: 1 }
          ])
        };
        """
        try Data(script.utf8).write(to: dir.appending(path: "index.js"))
        let manifest = ExtensionManifestDTO(
            id: extID, name: "MD Refresh", versionName: "1.0.0", versionCode: 10000,
            apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
            supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://mdrefresh.test",
            authors: ["t"], changelog: "init"
        )
        try JSONEncoder().encode(manifest).write(to: dir.appending(path: "manifest.json"))
        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: extID, name: "MD Refresh", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", lang: "en", baseURL: "https://mdrefresh.test", supportsLatest: true,
                sha256: String(repeating: "e", count: 64), bundleRelativePath: paths.relativeBundlePath(for: extID)
            ),
            syncSource: true
        )

        let savedManga = try await mangaRepo.upsertManga(
            Manga(sourceID: extID, url: "/m/1", title: "Original Title", isFavorite: true)
        )
        let mangaID = try #require(savedManga.id)
        _ = try await chapterRepo.mergeRemoteChapters(
            mangaID: mangaID,
            chapters: [RemoteChapterDTO(url: "/ch/1", name: "Chapter 1", chapterNumber: 1)]
        )
        let ch1 = try #require(try await chapterRepo.fetchChapters(mangaID: mangaID).first)
        let ch1ID = try #require(ch1.id)
        try await chapterRepo.updateProgress(chapterID: ch1ID, lastPage: 7, totalPages: 20, isRead: true)
        try await chapterRepo.setBookmarked(chapterIDs: [ch1ID], isBookmarked: true)

        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths)
        let registry = SourceClientRegistry(
            installer: installer,
            installedRepository: extRepo,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0)
        )

        let vm = MangaDetailViewModel(
            mangaID: mangaID,
            mangaRepository: mangaRepo,
            chapterRepository: chapterRepo,
            categoryRepository: categoryRepo,
            historyRepository: historyRepo,
            sourceClientRegistry: registry
        )
        vm.manga = try await mangaRepo.fetchManga(id: mangaID)
        await vm.refreshFromSource()

        let updatedManga = try await mangaRepo.fetchManga(id: mangaID)
        #expect(updatedManga?.title == "Updated Title")
        #expect(updatedManga?.isFavorite == true)

        let chapters = try await chapterRepo.fetchChapters(mangaID: mangaID)
        #expect(chapters.count == 2)
        let mergedCh1 = try #require(chapters.first(where: { $0.url == "/ch/1" }))
        #expect(mergedCh1.name == "Chapter 1 Renamed")
        #expect(mergedCh1.isRead == true)
        #expect(mergedCh1.isBookmarked == true)
        #expect(mergedCh1.lastPageRead == 7)
        #expect(vm.refreshBanner?.contains("1") == true)

        await runtime.unload(extensionID: extID)
    }
}
