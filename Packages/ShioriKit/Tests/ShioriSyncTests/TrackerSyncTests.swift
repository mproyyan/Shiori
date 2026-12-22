import Foundation
import ShioriCore
import ShioriPersistence
import ShioriSync
import Testing

private struct TrackerMockResponse: Sendable {
    let statusCode: Int
    let body: String
}

private final class TrackerMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: @Sendable (URLRequest) -> TrackerMockResponse] = [:]

    static func register(host: String, handler: @escaping @Sendable (URLRequest) -> TrackerMockResponse) {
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
        let response = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(stub.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Tracker Sync (AniList, MAL, Offline Queue, Conflicts)")
struct TrackerSyncTests {
    @Test func aniListSearchBindAndOfflineQueueFlush() async throws {
        let host = "anilist-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { TrackerMockURLProtocol.unregister(host: host) }

        final class Flag: @unchecked Sendable {
            private let lock = NSLock()
            var isOffline = false
            func set(_ v: Bool) { lock.lock(); isOffline = v; lock.unlock() }
            func get() -> Bool { lock.lock(); defer { lock.unlock() }; return isOffline }
        }
        let flag = Flag()

        TrackerMockURLProtocol.register(host: host) { request in
            if flag.get() {
                return TrackerMockResponse(statusCode: 503, body: #"{"errors":[{"message":"Offline"}]}"#)
            }
            let bodyData: Data = {
                if let direct = request.httpBody { return direct }
                guard let stream = request.httpBodyStream else { return Data() }
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count > 0 { data.append(buffer, count: count) } else { break }
                }
                return data
            }()
            let body = String(data: bodyData, encoding: .utf8) ?? ""
            if body.contains("Viewer") {
                return TrackerMockResponse(statusCode: 200, body: #"{"data":{"Viewer":{"id":10,"name":"ShioriFan","avatar":{"medium":null}}}}"#)
            }
            if body.contains("SaveMediaListEntry") {
                return TrackerMockResponse(statusCode: 200, body: #"{"data":{"SaveMediaListEntry":{"status":"CURRENT","progress":5,"score":85}}}"#)
            }
            if body.contains("mediaListEntry") {
                return TrackerMockResponse(statusCode: 200, body: #"{"data":{"Media":{"chapters":100,"mediaListEntry":{"status":"CURRENT","progress":2,"score":80}}}}"#)
            }
            return TrackerMockResponse(statusCode: 200, body: #"{"data":{"Page":{"media":[{"id":123,"title":{"userPreferred":"Frieren"},"chapters":100,"status":"RELEASING","siteUrl":"https://anilist.co/manga/123"}]}}}"#)
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TrackerMockURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let tokenStore = InMemoryTrackerTokenStore()
        let aniList = AniListClient(tokenStore: tokenStore, endpointURL: URL(string: "https://\(host)/graphql")!, urlSession: session)

        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/m/al", title: "Frieren", isFavorite: true)
        )
        let mangaID = try #require(manga.id)

        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.anilist: aniList],
            conflictPolicyProvider: { .keepHigher }
        )

        let account = try await coordinator.connectAccount(serviceID: .anilist, token: OAuthToken(accessToken: "tok-al"))
        #expect(account.username == "ShioriFan")

        let results = try await coordinator.search(serviceID: .anilist, query: "Frieren")
        #expect(results.first?.remoteMediaID == "123")

        var binding = try await coordinator.bind(mangaID: mangaID, result: results[0])
        #expect(binding.lastChapterRead == 2)

        // Go offline -> chapter completion queues pending push.
        flag.set(true)
        await coordinator.onChapterCompleted(mangaID: mangaID, chapterNumber: 5)
        binding = try #require(try await trackerRepo.fetchBindings(mangaID: mangaID).first)
        #expect(binding.syncState == .pendingPush)
        #expect(try await trackerRepo.fetchPendingSyncCount() == 1)

        // Back online -> flush drains queue cleanly.
        flag.set(false)
        let flushed = await coordinator.flushPendingQueue(now: Date().addingTimeInterval(60))
        #expect(flushed == 1)
        #expect(try await trackerRepo.fetchPendingSyncCount() == 0)
        #expect(try await trackerRepo.fetchBindings(mangaID: mangaID).first?.syncState == .synced)
    }

    @Test func malClientRefreshesTokenOn401AndConflictPolicyAlwaysAsk() async throws {
        let host = "mal-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { TrackerMockURLProtocol.unregister(host: host) }

        TrackerMockURLProtocol.register(host: host) { request in
            if request.url?.path == "/v1/oauth2/token" {
                return TrackerMockResponse(statusCode: 200, body: #"{"access_token":"fresh-tok","refresh_token":"fresh-ref","expires_in":3600}"#)
            }
            let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
            if auth == "Bearer expired-tok" {
                return TrackerMockResponse(statusCode: 401, body: #"{"error":"unauthorized"}"#)
            }
            if request.httpMethod == "PATCH" {
                return TrackerMockResponse(statusCode: 200, body: #"{"status":"reading","num_chapters_read":7,"score":9}"#)
            }
            return TrackerMockResponse(statusCode: 200, body: #"{"num_chapters":50,"my_list_status":{"status":"reading","num_chapters_read":12,"score":9}}"#)
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TrackerMockURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let tokenStore = InMemoryTrackerTokenStore()
        try tokenStore.saveToken(OAuthToken(accessToken: "expired-tok", refreshToken: "old-ref"), for: .myanimelist)

        let mal = MALClient(
            tokenStore: tokenStore,
            clientIDProvider: { "test-client-id" },
            apiBaseURL: URL(string: "https://\(host)/v2")!,
            tokenURL: URL(string: "https://\(host)/v1/oauth2/token")!,
            urlSession: session
        )

        let remote = try await mal.fetchEntry(remoteMediaID: "42")
        #expect(remote?.lastChapterRead == 12)
        #expect(try tokenStore.loadToken(for: .myanimelist)?.accessToken == "fresh-tok")

        // Verify .alwaysAsk surfaces conflict instead of overwriting silently.
        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/m/mal", title: "MAL Test", isFavorite: true)
        )
        let binding = try await trackerRepo.upsertBinding(
            TrackerBinding(mangaID: try #require(manga.id), serviceID: .myanimelist, remoteMediaID: "42", remoteTitle: "MAL Test", status: .reading, lastChapterRead: 4)
        )
        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.myanimelist: mal],
            conflictPolicyProvider: { .alwaysAsk }
        )
        let outcome = try await coordinator.pullRemote(binding: binding)
        if case .conflict(let local, let remoteEntry) = outcome {
            #expect(local == 4)
            #expect(remoteEntry.lastChapterRead == 12)
        } else {
            Issue.record("Expected conflict outcome, got \(outcome)")
        }
    }
}
