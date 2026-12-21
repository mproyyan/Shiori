import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import Testing
@testable import Shiori

private struct AppExtMockResponse: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
}

private final class AppExtMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: @Sendable (URLRequest) -> AppExtMockResponse] = [:]

    static func register(host: String, handler: @escaping @Sendable (URLRequest) -> AppExtMockResponse) {
        lock.lock()
        handlers[host.lowercased()] = handler
        lock.unlock()
    }

    static func unregister(host: String) {
        lock.lock()
        handlers.removeValue(forKey: host.lowercased())
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host?.lowercased() else { return false }
        lock.lock()
        defer { lock.unlock() }
        return handlers[host] != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host?.lowercased() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let handler = Self.handlers[host]
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let stub = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
@Suite("ExtensionReposViewModel")
struct ExtensionReposViewModelTests {
    @Test("Validates HTTPS URL, gates add on trust confirmation, and removes repo keeping extensions")
    func httpsTrustAndRemoveFlow() async throws {
        let host = "app-repo-\(UUID().uuidString.prefix(6).lowercased()).test"
        defer { AppExtMockURLProtocol.unregister(host: host) }

        let scriptBytes = Data("globalThis.ShioriExtension = { getFilterList: () => [] };".utf8)
        let sha = ExtensionInstaller.sha256Hex(scriptBytes)
        let indexJSON = try JSONSerialization.data(withJSONObject: [
            "indexVersion": 1,
            "name": "App Test Repo",
            "updatedAt": "2026-12-21T00:00:00Z",
            "extensions": [[
                "id": "en.apprepo",
                "name": "App Repo Ext",
                "versionName": "1.0.0",
                "versionCode": 10000,
                "apiVersion": "1.0",
                "minAppVersion": "1.0.0",
                "lang": "en",
                "nsfw": false,
                "supportsLatest": true,
                "allowInsecureHTTP": false,
                "baseUrl": "https://apprepo.test",
                "authors": ["tester"],
                "changelog": "Init",
                "entry": "ext.js",
                "sha256": sha
            ]]
        ])

        AppExtMockURLProtocol.register(host: host) { req in
            if req.url?.path == "/index.min.json" {
                return AppExtMockResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: indexJSON)
            }
            return AppExtMockResponse(statusCode: 200, headers: ["Content-Type": "application/javascript"], body: scriptBytes)
        }

        let root = FileManager.default.temporaryDirectory.appending(path: "ShioriVMRepo-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = ExtensionStoragePaths(
            extensionsRoot: root.appending(path: "Ext"),
            indexCacheDirectory: root.appending(path: "Cache"),
            kvStorageDirectory: root.appending(path: "KV")
        )
        let db = try DatabaseManager.makeInMemory()
        let repoRepo = GRDBExtensionRepoRepository(databaseManager: db)
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager(configuration: RuntimeConfiguration(storageDirectory: paths.kvStorageDirectory))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AppExtMockURLProtocol.self]
        let session = URLSession(configuration: config)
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

        let vm = ExtensionReposViewModel(repoRepository: repoRepo, repoService: service, installer: installer)

        // Reject HTTP URL before trust sheet.
        vm.newRepoURL = "http://\(host)/index.min.json"
        await vm.requestAddRepository()
        #expect(vm.isShowingTrustConfirmation == false)
        #expect(vm.errorMessage != nil)

        // Valid HTTPS triggers trust confirmation.
        vm.newRepoURL = "https://\(host)/index.min.json"
        await vm.requestAddRepository()
        #expect(vm.isShowingTrustConfirmation == true)

        await vm.confirmAddRepository()
        let repos = try await repoRepo.fetchRepos()
        #expect(repos.count == 1)
        #expect(vm.newRepoURL.isEmpty)

        // Remove repo keeping installed extensions.
        let repo = try #require(repos.first)
        await vm.removeRepository(repo, uninstallExtensions: false)
        #expect(try await repoRepo.fetchRepos().isEmpty)
    }
}
