import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing

@Suite("ExtensionInstaller Atomic Integrity & Lifecycle")
struct ExtensionInstallerTests {
    @Test func validInstallUpdateRollbackAndLifecycleSync() async throws {
        let host = ExtTestHarness.uniqueHost(prefix: "installer")
        defer { ExtensionMockURLProtocol.unregister(host: host) }

        let (tempRoot, paths) = try ExtTestHarness.makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let v1Script = """
        globalThis.ShioriExtension = {
          getFilterList: () => [{ type: "header", name: "v1" }]
        };
        """
        let v1Bytes = Data(v1Script.utf8)
        let v1SHA = ExtensionInstaller.sha256Hex(v1Bytes)

        let brokenV2Bytes = Data("globalThis.ShioriExtension = { broken: ( };".utf8)
        let brokenV2SHA = ExtensionInstaller.sha256Hex(brokenV2Bytes)

        let v2Script = """
        globalThis.ShioriExtension = {
          getFilterList: () => [{ type: "header", name: "v2" }]
        };
        """
        let v2Bytes = Data(v2Script.utf8)
        let v2SHA = ExtensionInstaller.sha256Hex(v2Bytes)

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        ExtensionMockURLProtocol.register(host: host) { request in
            switch request.url?.path {
            case "/v1.js": return ExtMockResponse(body: v1Bytes)
            case "/broken-v2.js": return ExtMockResponse(body: brokenV2Bytes)
            case "/v2.js": return ExtMockResponse(body: v2Bytes)
            case "/icon.png": return ExtMockResponse(body: fakePNG)
            default: return ExtMockResponse(statusCode: 404)
            }
        }

        let db = try DatabaseManager.makeInMemory()
        let repoRepo = GRDBExtensionRepoRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let mangaRepo = GRDBMangaRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))
        let installer = ExtensionInstaller(
            installedRepository: extRepo,
            runtimeManager: runtime,
            storagePaths: paths,
            maxBundleBytes: 64 * 1024,
            urlValidator: URLValidator(allowInsecureHTTP: false, resolveDNS: false),
            urlSession: ExtTestHarness.makeSession()
        )

        let repo = try await repoRepo.upsertRepo(
            ExtensionRepo(url: "https://\(host)/index.min.json", name: "Test Repo")
        )
        let repoID = try #require(repo.id)

        // 1. Checksum mismatch aborts cleanly without creating extension dir.
        let badSHAItem = CatalogExtensionItem(
            manifest: ExtensionManifestDTO(
                id: "en.testext", name: "Test", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
                supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://sample.test",
                entry: "v1.js", iconURL: "icon.png", sha256: String(repeating: "0", count: 64),
                authors: ["tester"], changelog: "bad"
            ),
            repoID: repoID, repoName: "Test Repo", repoURL: repo.url,
            resolvedBundleURL: URL(string: "https://\(host)/v1.js")!,
            resolvedIconURL: URL(string: "https://\(host)/icon.png")!,
            isCompatible: true
        )
        do {
            _ = try await installer.installOrUpdate(badSHAItem)
            Issue.record("Expected checksumMismatch")
        } catch let error as ExtensionError {
            #expect(error == .checksumMismatch(expected: String(repeating: "0", count: 64), actual: v1SHA))
        }
        #expect(!FileManager.default.fileExists(atPath: paths.extensionDirectory(for: "en.testext").path))

        // 2. Valid v1.0.0 install.
        let v1Item = CatalogExtensionItem(
            manifest: ExtensionManifestDTO(
                id: "en.testext", name: "Test", versionName: "1.0.0", versionCode: 10000,
                apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
                supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://sample.test",
                entry: "v1.js", iconURL: "icon.png", sha256: v1SHA,
                authors: ["tester"], changelog: "v1"
            ),
            repoID: repoID, repoName: "Test Repo", repoURL: repo.url,
            resolvedBundleURL: URL(string: "https://\(host)/v1.js")!,
            resolvedIconURL: URL(string: "https://\(host)/icon.png")!,
            isCompatible: true
        )
        let installedV1 = try await installer.installOrUpdate(v1Item)
        #expect(installedV1.versionName == "1.0.0")
        #expect(installedV1.iconRelativePath == "en.testext/icon.png")

        let clientV1 = await runtime.makeClient(for: "en.testext")
        #expect(try await clientV1.getFilterList() == [.header(name: "v1")])

        // 3. Broken v2.0.0 fails dry-run; v1.0.0 stays intact and runnable!
        let brokenItem = CatalogExtensionItem(
            manifest: ExtensionManifestDTO(
                id: "en.testext", name: "Test", versionName: "2.0.0", versionCode: 20000,
                apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
                supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://sample.test",
                entry: "broken-v2.js", iconURL: nil, sha256: brokenV2SHA,
                authors: ["tester"], changelog: "broken"
            ),
            repoID: repoID, repoName: "Test Repo", repoURL: repo.url,
            resolvedBundleURL: URL(string: "https://\(host)/broken-v2.js")!,
            resolvedIconURL: nil,
            isCompatible: true
        )
        do {
            _ = try await installer.installOrUpdate(brokenItem)
            Issue.record("Expected dryRunFailed")
        } catch let error as ExtensionError {
            if case .dryRunFailed = error { } else { Issue.record("Unexpected: \(error)") }
        }
        #expect(try await extRepo.fetchInstalledExtension(id: "en.testext")?.versionName == "1.0.0")
        #expect(try await clientV1.getFilterList() == [.header(name: "v1")])

        // 4. Valid v2.0.0 update swaps atomically and removes backup.
        let v2Item = CatalogExtensionItem(
            manifest: ExtensionManifestDTO(
                id: "en.testext", name: "Test", versionName: "2.0.0", versionCode: 20000,
                apiVersion: "1.0", minAppVersion: "1.0.0", lang: "en", nsfw: false,
                supportsLatest: true, allowInsecureHTTP: false, baseURL: "https://sample.test",
                entry: "v2.js", iconURL: nil, sha256: v2SHA,
                authors: ["tester"], changelog: "v2"
            ),
            repoID: repoID, repoName: "Test Repo", repoURL: repo.url,
            resolvedBundleURL: URL(string: "https://\(host)/v2.js")!,
            resolvedIconURL: nil,
            isCompatible: true
        )
        let installedV2 = try await installer.installOrUpdate(v2Item)
        #expect(installedV2.versionName == "2.0.0")
        #expect(!FileManager.default.fileExists(atPath: paths.backupDirectory(for: "en.testext").path))
        #expect(try await clientV1.getFilterList() == [.header(name: "v2")])

        // 5. Disable unloads runtime immediately.
        try await installer.setEnabled(extensionID: "en.testext", isEnabled: false)
        #expect(await runtime.state(for: "en.testext") == .unloaded)

        // 6. Link a library manga, then uninstall -> manga preserved.
        let savedManga = try await mangaRepo.upsertManga(
            Manga(sourceID: "en.testext", url: "/m/1", title: "Keep Me", isFavorite: true)
        )
        try await installer.uninstall(extensionID: "en.testext")
        #expect(try await extRepo.fetchInstalledExtension(id: "en.testext") == nil)
        #expect(try await mangaRepo.fetchManga(id: try #require(savedManga.id))?.title == "Keep Me")
    }

    @Test func companionRepoMangaDexBundleVerifiesAndLoadsIfPresent() async throws {
        let repoRoot = URL(fileURLWithPath: "/Users/royyan/Developments/js/Shiori-Extensions/dist", isDirectory: true)
        let indexURL = repoRoot.appending(path: "index.json")
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            return
        }

        let indexData = try Data(contentsOf: indexURL)
        let index = try JSONDecoder().decode(ExtensionRepoIndexDTO.self, from: indexData)
        let manifest = try #require(index.extensions.first(where: { $0.id == "en.mangadex" }))
        let entry = try #require(manifest.entry)
        let bundleURL = repoRoot.appending(path: entry)
        let bundleData = try Data(contentsOf: bundleURL)

        let actualSHA = ExtensionInstaller.sha256Hex(bundleData)
        #expect(actualSHA == manifest.sha256?.lowercased())

        let runtime = JSRuntimeManager()
        let script = try #require(String(data: bundleData, encoding: .utf8))
        try await runtime.load(manifest: manifest, script: script)
        let client = await runtime.makeClient(for: manifest.id)
        let filters = try await client.getFilterList()
        #expect(!filters.isEmpty)
        await runtime.unload(extensionID: manifest.id)
    }
}
