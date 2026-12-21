import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

@MainActor
@Suite("ExtensionsViewModel")
struct ExtensionsViewModelTests {
    @Test("Hides NSFW by default, groups Updates/Installed/Available, and filters by search and language")
    func groupingAndFilters() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriVMExt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = ExtensionStoragePaths(
            extensionsRoot: root.appending(path: "Ext"),
            indexCacheDirectory: root.appending(path: "Cache"),
            kvStorageDirectory: root.appending(path: "KV")
        )
        try paths.prepareDirectories()

        let db = try DatabaseManager.makeInMemory()
        let repoRepo = GRDBExtensionRepoRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))

        let savedRepo = try await repoRepo.upsertRepo(
            ExtensionRepo(url: "https://filter.test/index.min.json", name: "Filter Repo", extensionCount: 3)
        )
        let repoID = try #require(savedRepo.id)

        // Seed cached index with 1 update (en.one v2), 1 available safe (ja.two), 1 available NSFW (en.nsfw).
        let sha = String(repeating: "c", count: 64)
        let indexJSON = try JSONSerialization.data(withJSONObject: [
            "indexVersion": 1,
            "name": "Filter Repo",
            "updatedAt": "2026-12-21T00:00:00Z",
            "extensions": [
                [
                    "id": "en.one", "name": "One Source", "versionName": "2.0.0", "versionCode": 20000,
                    "apiVersion": "1.0", "minAppVersion": "1.0.0", "lang": "en", "nsfw": false,
                    "supportsLatest": true, "allowInsecureHTTP": false, "baseUrl": "https://one.test",
                    "authors": ["a"], "changelog": "v2", "entry": "one.js", "sha256": sha
                ],
                [
                    "id": "ja.two", "name": "Two Source", "versionName": "1.0.0", "versionCode": 10000,
                    "apiVersion": "1.0", "minAppVersion": "1.0.0", "lang": "ja", "nsfw": false,
                    "supportsLatest": true, "allowInsecureHTTP": false, "baseUrl": "https://two.test",
                    "authors": ["b"], "changelog": "v1", "entry": "two.js", "sha256": sha
                ],
                [
                    "id": "en.nsfw", "name": "Adult Source", "versionName": "1.0.0", "versionCode": 10000,
                    "apiVersion": "1.0", "minAppVersion": "1.0.0", "lang": "en", "nsfw": true,
                    "supportsLatest": false, "allowInsecureHTTP": false, "baseUrl": "https://nsfw.test",
                    "authors": ["c"], "changelog": "v1", "entry": "nsfw.js", "sha256": sha
                ]
            ]
        ])
        try indexJSON.write(to: paths.cachedIndexURL(forRepoID: repoID), options: .atomic)

        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: "en.one", repoID: repoID, name: "One Source", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", lang: "en", baseURL: "https://one.test", sha256: sha, bundleRelativePath: "en.one/index.js"
            ),
            syncSource: true
        )

        let validator = URLValidator(allowInsecureHTTP: false, resolveDNS: false)
        let service = ExtensionRepoService(
            repoRepository: repoRepo, installedRepository: extRepo, storagePaths: paths, urlValidator: validator
        )
        let installer = ExtensionInstaller(
            installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths, urlValidator: validator
        )

        let vm = ExtensionsViewModel(installedRepository: extRepo, repoService: service, installer: installer)
        #expect(vm.showNSFW == false)

        vm.startObserving()
        await vm.loadCachedCatalog()
        // Wait briefly for ValueObservation initial emission.
        for _ in 0..<20 where vm.installedExtensions.isEmpty {
            try await Task.sleep(for: .milliseconds(25))
        }

        #expect(vm.updatesAvailable.map(\.id) == ["en.one"])
        #expect(vm.availableByLanguage.flatMap(\.items).map { $0.manifest.id } == ["ja.two"])

        vm.showNSFW = true
        #expect(vm.availableByLanguage.flatMap(\.items).map { $0.manifest.id }.sorted() == ["en.nsfw", "ja.two"])

        vm.selectedLanguages = ["ja"]
        #expect(vm.availableByLanguage.flatMap(\.items).map { $0.manifest.id } == ["ja.two"])

        vm.selectedLanguages = []
        vm.searchText = "adult"
        #expect(vm.availableByLanguage.flatMap(\.items).map { $0.manifest.id } == ["en.nsfw"])

        vm.stopObserving()
    }
}
