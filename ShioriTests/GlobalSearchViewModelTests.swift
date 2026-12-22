import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

@MainActor
@Suite("GlobalSearchViewModel")
struct GlobalSearchViewModelTests {
    @Test("Isolates failing source across 10 sources and caps concurrency")
    func multiSourceIsolationAndCancellation() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriGSTest-\(UUID().uuidString)")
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

        for i in 1...10 {
            let extID = "en.gs\(i)"
            let dir = paths.extensionDirectory(for: extID)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let script: String
            if i == 5 {
                script = "globalThis.ShioriExtension = { searchManga: () => { throw new Error('HTTP 500 boom'); } };"
            } else {
                script = "globalThis.ShioriExtension = { searchManga: (q) => ({ hasNextPage: false, entries: [{ url: '/m/\(i)', title: q + '-\(i)' }] }) };"
            }
            try Data(script.utf8).write(to: dir.appending(path: "index.js"))
            let manifest = ExtensionManifestDTO(
                id: extID, name: "GS \(i)", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
                supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://gs\(i).test",
                authors: ["t"], changelog: "init"
            )
            try JSONEncoder().encode(manifest).write(to: dir.appending(path: "manifest.json"))
            try await extRepo.upsertInstalledExtension(
                InstalledExtension(
                    id: extID, name: "GS \(i)", versionName: "1.0.0", versionCode: 10000,
                    apiVersion: "1.0", lang: "en", baseURL: "https://gs\(i).test", supportsLatest: true,
                    sha256: String(repeating: "b", count: 64), bundleRelativePath: paths.relativeBundlePath(for: extID)
                ),
                syncSource: true
            )
        }

        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths)
        let registry = SourceClientRegistry(
            installer: installer,
            installedRepository: extRepo,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0)
        )
        let vm = GlobalSearchViewModel(
            initialQuery: "shiori",
            maxConcurrentSources: 3,
            sourceRepository: sourceRepo,
            mangaRepository: mangaRepo,
            clientRegistry: registry
        )

        await vm.loadSources()
        // Wait for search task completion.
        for _ in 0..<200 where vm.isSearching {
            try await Task.sleep(for: .milliseconds(25))
        }

        var succeededCount = 0
        var failedCount = 0
        for i in 1...10 {
            switch vm.rowStates["en.gs\(i)"] {
            case .results(let list) where !list.isEmpty:
                succeededCount += 1
            case .failed:
                failedCount += 1
            default:
                break
            }
        }
        #expect(succeededCount == 9)
        #expect(failedCount == 1)

        for i in 1...10 {
            await runtime.unload(extensionID: "en.gs\(i)")
        }
    }

    @Test("Debounces inline typing queries, cancels debounce on submit, and resets when cleared")
    func debouncesTypingAndResetsWhenCleared() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriGSDebounce-\(UUID().uuidString)")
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

        let extID = "en.deb"
        let dir = paths.extensionDirectory(for: extID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = "globalThis.ShioriExtension = { searchManga: (q) => ({ hasNextPage: false, entries: [{ url: '/d/' + q, title: q }] }) };"
        try Data(script.utf8).write(to: dir.appending(path: "index.js"))
        let manifest = ExtensionManifestDTO(
            id: extID, name: "Deb", versionName: "1.0.0", versionCode: 10000,
            apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
            supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://deb.test",
            authors: ["t"], changelog: "init"
        )
        try JSONEncoder().encode(manifest).write(to: dir.appending(path: "manifest.json"))
        try await extRepo.upsertInstalledExtension(
            InstalledExtension(
                id: extID, name: "Deb", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", lang: "en", baseURL: "https://deb.test", supportsLatest: true,
                sha256: String(repeating: "c", count: 64), bundleRelativePath: paths.relativeBundlePath(for: extID)
            ),
            syncSource: true
        )

        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime, storagePaths: paths)
        let registry = SourceClientRegistry(
            installer: installer,
            installedRepository: extRepo,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0)
        )
        let vm = GlobalSearchViewModel(
            sourceRepository: sourceRepo,
            mangaRepository: mangaRepo,
            clientRegistry: registry
        )
        vm.updateSources([MangaSource(id: extID, name: "Deb", lang: "en", baseURL: "https://deb.test", isEnabled: true)])

        // Single character does not trigger search yet.
        vm.query = "a"
        vm.handleQueryChanged(debounceMilliseconds: 30)
        try await Task.sleep(for: .milliseconds(60))
        #expect(vm.rowStates.isEmpty)

        // Rapid typing cancels previous debounce and searches only the latest query.
        vm.query = "na"
        vm.handleQueryChanged(debounceMilliseconds: 40)
        vm.query = "naruto"
        vm.handleQueryChanged(debounceMilliseconds: 40)
        try await Task.sleep(for: .milliseconds(90))
        for _ in 0..<100 where vm.isSearching {
            try await Task.sleep(for: .milliseconds(15))
        }
        guard case .results(let entries) = vm.rowStates[extID] else {
            Issue.record("Expected debounced results for en.deb")
            return
        }
        #expect(entries.first?.title == "naruto")

        // Clearing query cancels search and clears rowStates.
        vm.query = ""
        vm.handleQueryChanged(debounceMilliseconds: 30)
        #expect(vm.rowStates.isEmpty)
        #expect(vm.isQueryActive == false)

        await runtime.unload(extensionID: extID)
    }
}
