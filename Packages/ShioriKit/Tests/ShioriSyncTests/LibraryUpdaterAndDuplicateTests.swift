import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import ShioriSync
import Testing

@Suite("LibraryUpdater and DuplicateDetector")
struct LibraryUpdaterAndDuplicateTests {
    @Test func smartUpdateSkipsCompletedLocalAndMergesNewChapters() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "ShioriUpdTest-\(UUID().uuidString)", directoryHint: .isDirectory)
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
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))

        let extID = "en.updsrc"
        let dir = paths.extensionDirectory(for: extID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = """
        globalThis.ShioriExtension = {
          getChapterList: () => ([
            { url: "/ch/1", name: "Ch 1", chapterNumber: 1 },
            { url: "/ch/2", name: "Ch 2", chapterNumber: 2 }
          ])
        };
        """
        try Data(script.utf8).write(to: dir.appending(path: "index.js"))
        let manifest = ExtensionManifestDTO(
            id: extID, name: "Upd Src", versionName: "1.0.0", versionCode: 10000,
            apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
            supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://upd.test",
            authors: ["t"], changelog: "init"
        )
        try JSONEncoder().encode(manifest).write(to: dir.appending(path: "manifest.json"))
        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: extID, name: "Upd Src", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", lang: "en", baseURL: "https://upd.test",
                sha256: String(repeating: "f", count: 64), bundleRelativePath: paths.relativeBundlePath(for: extID)
            ),
            syncSource: true
        )

        let ongoing = try await mangaRepo.upsertManga(
            Manga(sourceID: extID, url: "/m/1", title: "Ongoing", status: .ongoing, isFavorite: true)
        )
        _ = try await mangaRepo.upsertManga(
            Manga(sourceID: extID, url: "/m/2", title: "Completed", status: .completed, isFavorite: true)
        )
        _ = try await mangaRepo.upsertManga(
            Manga(sourceID: "fixture", url: "/m/3", title: "Local Fixture", status: .ongoing, isFavorite: true)
        )

        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths)
        let registry = SourceClientRegistry(
            installer: installer,
            installedRepository: extRepo,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0)
        )
        let updater = LibraryUpdater(databaseManager: db, chapterRepository: chapterRepo, clientRegistry: registry)

        let summary = await updater.updateLibrary(settings: SyncSettings(skipCompleted: true))
        #expect(summary.updatedMangaCount == 1)
        #expect(summary.newChaptersCount == 2)
        #expect(try await chapterRepo.fetchChapters(mangaID: try #require(ongoing.id)).count == 2)

        await runtime.unload(extensionID: extID)
    }

    @Test func duplicateDetectorMatchesTrackerIDsAndNormalizedTitlesAndRespectsIgnores() {
        let m1 = Manga(id: 1, sourceID: "s1", url: "/1", title: "Frieren: Beyond Journey's End")
        let m2 = Manga(id: 2, sourceID: "s2", url: "/2", title: "Frieren Beyond Journeys End [Digital]")
        let m3 = Manga(id: 3, sourceID: "s3", url: "/3", title: "Totally Different Title")
        let m4 = Manga(id: 4, sourceID: "s4", url: "/4", title: "Alt Name Only")

        let bindings = [
            TrackerBinding(mangaID: 3, serviceID: .anilist, remoteMediaID: "777", remoteTitle: "Shared"),
            TrackerBinding(mangaID: 4, serviceID: .anilist, remoteMediaID: "777", remoteTitle: "Shared")
        ]

        let found = DuplicateDetector.findDuplicates(manga: [m1, m2, m3, m4], bindings: bindings)
        #expect(found.count == 2)
        #expect(found[0].confidence == 1.0) // Exact tracker ID match first
        #expect(found[1].confidence >= 0.90) // Normalized fuzzy match

        let filtered = DuplicateDetector.findDuplicates(
            manga: [m1, m2, m3, m4],
            bindings: bindings,
            ignoredPairs: ["1:2"]
        )
        #expect(filtered.count == 1)
    }
}
