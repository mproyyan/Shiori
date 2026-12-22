import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing
@testable import Shiori

private struct FakeTrackerClient: TrackerClient {
    let serviceID: TrackerServiceID = .anilist

    func fetchCurrentUser() async throws -> TrackerAccount {
        TrackerAccount(serviceID: .anilist, username: "DemoUser")
    }

    func search(query: String) async throws -> [TrackerSearchResult] {
        [TrackerSearchResult(serviceID: .anilist, remoteMediaID: "555", title: query, totalChapters: 50)]
    }

    func fetchEntry(remoteMediaID: String) async throws -> TrackerRemoteEntry? {
        TrackerRemoteEntry(serviceID: .anilist, remoteMediaID: remoteMediaID, status: .reading, lastChapterRead: 10, totalChapters: 50, score: 8)
    }

    func updateEntry(_ update: TrackerEntryUpdate) async throws -> TrackerRemoteEntry {
        TrackerRemoteEntry(serviceID: .anilist, remoteMediaID: update.remoteMediaID, status: update.status, lastChapterRead: update.lastChapterRead, score: update.score)
    }

    func refreshTokenIfNeeded() async throws {}
}

@MainActor
@Suite("TrackingViewModels")
struct TrackingViewModelTests {
    @Test("Connects tracker, searches, binds, and resolves conflict")
    func connectBindAndConflict() async throws {
        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let settingsStore = UserDefaultsSettingsStore(userDefaults: UserDefaults(suiteName: "ShioriTrackVM-\(UUID().uuidString)")!)
        let tokenStore = InMemoryTrackerTokenStore()
        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.anilist: FakeTrackerClient()],
            conflictPolicyProvider: { .alwaysAsk }
        )

        _ = try await coordinator.connectAccount(serviceID: .anilist, token: OAuthToken(accessToken: "demo"))
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/t/1", title: "Tracked Manga", isFavorite: true)
        )
        let mangaID = try #require(manga.id)

        let sheetVM = TrackingSheetViewModel(
            mangaID: mangaID,
            mangaTitle: "Tracked Manga",
            trackerRepository: trackerRepo,
            coordinator: coordinator
        )
        await sheetVM.load()
        #expect(sheetVM.accounts.count == 1)

        await sheetVM.search(service: .anilist)
        #expect(sheetVM.searchResults.count == 1)

        await sheetVM.bind(sheetVM.searchResults[0])
        var binding = try #require(sheetVM.binding(for: .anilist))
        #expect(binding.lastChapterRead == 10)

        // Mutate local chapter to 4 and pull remote (10) -> conflict under .alwaysAsk.
        binding.lastChapterRead = 4
        binding = try await trackerRepo.upsertBinding(binding)
        await sheetVM.pullSync(binding)
        #expect(sheetVM.pendingConflict != nil)

        await sheetVM.resolveConflict(useRemote: true)
        #expect(sheetVM.binding(for: .anilist)?.lastChapterRead == 10)
        #expect(sheetVM.pendingConflict == nil)
    }

    @Test("Credential login connects Kitsu and MangaUpdates, clears password, and disconnects")
    func credentialLoginAndDisconnect() async throws {
        let host = "cred-vm-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { CredMockURLProtocol.unregister(host: host) }

        CredMockURLProtocol.register(host: host) { request in
            let path = request.url?.path ?? ""
            if path == "/api/oauth/token" {
                return (200, #"{"access_token":"kitsu-tok","refresh_token":"kitsu-ref","expires_in":3600,"token_type":"bearer"}"#)
            }
            if path == "/api/edge/users" {
                return (200, #"{"data":[{"id":"10","type":"users","attributes":{"name":"KitsuUser"}}]}"#)
            }
            if path == "/v1/account/login" {
                return (200, #"{"status":"success","reason":"OK","context":{"session_token":"mu-tok"}}"#)
            }
            if path == "/v1/account/profile" {
                return (200, #"{"user_id":20,"username":"MUUser"}"#)
            }
            return (404, "{}")
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [CredMockURLProtocol.self]
        let session = URLSession(configuration: cfg)

        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let suite = "ShioriCredTrackVM-\(UUID().uuidString)"
        let settingsStore = UserDefaultsSettingsStore(userDefaults: UserDefaults(suiteName: suite)!)
        let tokenStore = InMemoryTrackerTokenStore()

        let kitsu = KitsuClient(
            tokenStore: tokenStore,
            apiBaseURL: URL(string: "https://\(host)/api/edge")!,
            tokenURL: URL(string: "https://\(host)/api/oauth/token")!,
            urlSession: session
        )
        let mangaUpdates = MangaUpdatesClient(
            tokenStore: tokenStore,
            apiBaseURL: URL(string: "https://\(host)/v1")!,
            urlSession: session
        )
        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.kitsu: kitsu, .mangaupdates: mangaUpdates]
        )

        let settingsVM = TrackingSettingsViewModel(
            trackerRepository: trackerRepo,
            coordinator: coordinator,
            settingsStore: settingsStore
        )

        // Kitsu login
        settingsVM.beginCredentialLogin(for: .kitsu)
        settingsVM.loginUsername = "kitsu@example.com"
        settingsVM.loginPassword = "secret-password"
        await settingsVM.submitCredentialLogin()
        #expect(settingsVM.loginPassword.isEmpty)
        #expect(settingsVM.credentialLoginService == nil)
        #expect(try tokenStore.loadToken(for: .kitsu)?.accessToken == "kitsu-tok")
        #expect(try await trackerRepo.fetchAccount(serviceID: .kitsu)?.username == "KitsuUser")

        // MangaUpdates login
        settingsVM.beginCredentialLogin(for: .mangaupdates)
        settingsVM.loginUsername = "MUUser"
        settingsVM.loginPassword = "mu-password"
        await settingsVM.submitCredentialLogin()
        #expect(settingsVM.loginPassword.isEmpty)
        #expect(settingsVM.credentialLoginService == nil)
        #expect(try tokenStore.loadToken(for: .mangaupdates)?.accessToken == "mu-tok")
        #expect(try await trackerRepo.fetchAccount(serviceID: .mangaupdates)?.username == "MUUser")

        // Disconnect removes both account and token
        await settingsVM.disconnect(.kitsu)
        #expect(try tokenStore.loadToken(for: .kitsu) == nil)
        #expect(try await trackerRepo.fetchAccount(serviceID: .kitsu) == nil)
    }
}

private final class CredMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: @Sendable (URLRequest) -> (Int, String)] = [:]

    static func register(host: String, handler: @escaping @Sendable (URLRequest) -> (Int, String)) {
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
        let (code, body) = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
