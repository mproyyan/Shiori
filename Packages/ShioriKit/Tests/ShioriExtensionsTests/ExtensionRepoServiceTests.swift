import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing

@Suite("ExtensionRepoService")
struct ExtensionRepoServiceTests {
    @Test func addRefreshETag304AndRemoveRepo() async throws {
        let host = ExtTestHarness.uniqueHost(prefix: "repook")
        defer { ExtensionMockURLProtocol.unregister(host: host) }

        let (tempRoot, paths) = try ExtTestHarness.makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let bundleBytes = Data("globalThis.ShioriExtension = { getFilterList: () => [] };".utf8)
        let bundleSHA = ExtensionInstaller.sha256Hex(bundleBytes)
        let indexJSON = try ExtTestHarness.makeSampleIndexJSON(sha256: bundleSHA)

        final class RequestControl: @unchecked Sendable {
            private let lock = NSLock()
            var shouldReturn304 = false
            var shouldFail500 = false
            var sawIfNoneMatch: String?

            func update(return304: Bool? = nil, fail500: Bool? = nil) {
                lock.lock()
                if let return304 { shouldReturn304 = return304 }
                if let fail500 { shouldFail500 = fail500 }
                lock.unlock()
            }

            func recordAndSnapshot(ifNoneMatch: String?) -> (return304: Bool, fail500: Bool) {
                lock.lock()
                sawIfNoneMatch = ifNoneMatch
                let snap = (shouldReturn304, shouldFail500)
                lock.unlock()
                return snap
            }
        }
        let control = RequestControl()

        ExtensionMockURLProtocol.register(host: host) { request in
            if request.url?.path == "/index.min.json" {
                let snap = control.recordAndSnapshot(ifNoneMatch: request.value(forHTTPHeaderField: "If-None-Match"))
                if snap.fail500 {
                    return ExtMockResponse(statusCode: 500, string: "server error")
                }
                if snap.return304 {
                    return ExtMockResponse(statusCode: 304, headers: ["ETag": "\"v1\""])
                }
                return ExtMockResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "application/json", "ETag": "\"v1\""],
                    body: indexJSON
                )
            }
            if request.url?.path == "/bundles/en.sample-1.0.0.js" {
                return ExtMockResponse(statusCode: 200, body: bundleBytes)
            }
            return ExtMockResponse(statusCode: 404)
        }

        let db = try DatabaseManager.makeInMemory()
        let repoRepo = GRDBExtensionRepoRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))
        let session = ExtTestHarness.makeSession()
        let validator = URLValidator(allowInsecureHTTP: false, resolveDNS: false)

        let service = ExtensionRepoService(
            repoRepository: repoRepo,
            installedRepository: extRepo,
            storagePaths: paths,
            urlValidator: validator,
            urlSession: session
        )
        let installer = ExtensionInstaller(
            installedRepository: extRepo,
            runtimeManager: runtime,
            storagePaths: paths,
            urlValidator: validator,
            urlSession: session
        )

        let repoURL = "https://\(host)/index.min.json"
        let (repo, items) = try await service.addRepository(urlString: repoURL)
        let repoID = try #require(repo.id)
        #expect(repo.etag == "\"v1\"")
        #expect(items.count == 1)
        #expect(items[0].isCompatible == true)
        #expect(items[0].resolvedBundleURL.absoluteString == "https://\(host)/bundles/en.sample-1.0.0.js")

        // Conditional GET -> 304 reuses cache cleanly.
        control.update(return304: true)
        let cachedItems = try await service.refreshRepository(id: repoID)
        #expect(control.sawIfNoneMatch == "\"v1\"")
        #expect(cachedItems.count == 1)

        // HTTP 500 records lastError while preserving cached index.
        control.update(fail500: true)
        await #expect(throws: ExtensionError.self) {
            _ = try await service.refreshRepository(id: repoID)
        }
        let afterError = try await repoRepo.fetchRepo(id: repoID)
        #expect(afterError?.lastError?.contains("500") == true)
        #expect(try await service.loadCachedCatalog().count == 1)

        // Install extension, then remove repo keeping installed extensions.
        _ = try await installer.installOrUpdate(items[0])
        try await service.removeRepository(id: repoID, uninstallExtensions: false, installer: installer)
        let kept = try await extRepo.fetchInstalledExtension(id: "en.sample")
        #expect(kept != nil)
        #expect(kept?.repoID == nil)

        await runtime.unload(extensionID: "en.sample")
    }

    @Test func rejectsInsecurePrivateUnsupportedAndTraversalIndexes() async throws {
        let host = ExtTestHarness.uniqueHost(prefix: "repobad")
        defer { ExtensionMockURLProtocol.unregister(host: host) }

        let (tempRoot, paths) = try ExtTestHarness.makeTempPaths()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let validSHA = String(repeating: "a", count: 64)
        let badVersion = try ExtTestHarness.makeSampleIndexJSON(indexVersion: 2, sha256: validSHA)
        let badSHA = try ExtTestHarness.makeSampleIndexJSON(sha256: "not-a-sha")
        let traversal = try ExtTestHarness.makeSampleIndexJSON(entry: "../evil.js", sha256: validSHA)

        ExtensionMockURLProtocol.register(host: host) { request in
            switch request.url?.path {
            case "/v2.json": return ExtMockResponse(body: badVersion)
            case "/badsha.json": return ExtMockResponse(body: badSHA)
            case "/traversal.json": return ExtMockResponse(body: traversal)
            case "/malformed.json": return ExtMockResponse(string: "{not valid")
            default: return ExtMockResponse(statusCode: 404)
            }
        }

        let db = try DatabaseManager.makeInMemory()
        let service = ExtensionRepoService(
            repoRepository: GRDBExtensionRepoRepository(databaseManager: db),
            installedRepository: GRDBInstalledExtensionRepository(databaseManager: db),
            storagePaths: paths,
            urlValidator: URLValidator(allowInsecureHTTP: false, resolveDNS: false),
            urlSession: ExtTestHarness.makeSession()
        )

        await #expect(throws: ExtensionError.self) {
            _ = try await service.addRepository(urlString: "http://\(host)/index.json")
        }
        await #expect(throws: ExtensionError.self) {
            _ = try await service.addRepository(urlString: "https://127.0.0.1/index.json")
        }
        await #expect(throws: ExtensionError.unsupportedIndexVersion(2)) {
            _ = try await service.addRepository(urlString: "https://\(host)/v2.json")
        }
        await #expect(throws: ExtensionError.self) {
            _ = try await service.addRepository(urlString: "https://\(host)/badsha.json")
        }
        await #expect(throws: ExtensionError.self) {
            _ = try await service.addRepository(urlString: "https://\(host)/traversal.json")
        }
        await #expect(throws: ExtensionError.self) {
            _ = try await service.addRepository(urlString: "https://\(host)/malformed.json")
        }
    }
}
