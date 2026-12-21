import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

@MainActor
@Suite("ExtensionDetailViewModel")
struct ExtensionDetailViewModelTests {
    @Test("Loads details, counts library manga, disables extension, and builds redacted report")
    func detailControlsAndDiagnostics() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriVMDetail-\(UUID().uuidString)")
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
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))

        let savedRepo = try await repoRepo.upsertRepo(
            ExtensionRepo(url: "https://detail.test/index.min.json", name: "Detail Repo", extensionCount: 1)
        )
        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: "en.detail",
                repoID: savedRepo.id,
                name: "Detail Source",
                versionName: "1.0.0",
                versionCode: 10000,
                apiVersion: "1.0",
                lang: "en",
                baseURL: "https://detail.test",
                sha256: String(repeating: "d", count: 64),
                bundleRelativePath: "en.detail/index.js",
                authors: ["Tester"]
            ),
            syncSource: true
        )
        _ = try await mangaRepo.upsertManga(
            Manga(sourceID: "en.detail", url: "/m/1", title: "Fav 1", isFavorite: true)
        )
        try await extRepo.appendLog(
            PersistedExtensionLog(
                extensionID: "en.detail",
                level: "error",
                message: "Authorization: Bearer leak-token-123"
            ),
            maxRowsPerExtension: 200
        )

        let validator = URLValidator(allowInsecureHTTP: false, resolveDNS: false)
        let service = ExtensionRepoService(
            repoRepository: repoRepo, installedRepository: extRepo, storagePaths: paths, urlValidator: validator
        )
        let installer = ExtensionInstaller(
            installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths, urlValidator: validator
        )

        let vm = ExtensionDetailViewModel(
            extensionID: "en.detail",
            installedRepository: extRepo,
            repoRepository: repoRepo,
            repoService: service,
            installer: installer,
            runtimeManager: runtime,
            storagePaths: paths
        )
        await vm.load()

        #expect(vm.installed?.name == "Detail Source")
        #expect(vm.repoName == "Detail Repo")
        #expect(vm.libraryMangaCount == 1)

        let report = vm.buildDiagnosticReport(appVersion: "1.0.0", osVersion: "iOS 18.0")
        #expect(report.contains("en.detail v1.0.0"))
        #expect(!report.contains("leak-token-123"))
        #expect(report.contains("[REDACTED]"))

        await vm.setEnabled(false)
        #expect(vm.installed?.isEnabled == false)
        #expect(try await extRepo.fetchInstalledExtension(id: "en.detail")?.isEnabled == false)
        #expect(await runtime.state(for: "en.detail") == .unloaded)
    }
}
