import Foundation
import ShioriCore
import ShioriPersistence
@testable import ShioriSync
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

@Suite("Tracker Sync (AniList, MAL, Kitsu, MangaUpdates, Offline Queue, Conflicts)")
struct TrackerSyncTests {
    private static func readBodyString(from request: URLRequest) -> String {
        if let direct = request.httpBody {
            return String(data: direct, encoding: .utf8) ?? ""
        }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 { data.append(buffer, count: count) } else { break }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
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

    @Test func kitsuLoginSearchBindUpdateAndRefreshOn401() async throws {
        let host = "kitsu-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { TrackerMockURLProtocol.unregister(host: host) }

        final class State: @unchecked Sendable {
            private let lock = NSLock()
            var hasEntry = false
            var lastTokenBody = ""
            var lastCreateBody = ""
            var lastPatchBody = ""
            var sawRefreshGrant = false
            func withLock<T>(_ body: (State) -> T) -> T {
                lock.lock()
                defer { lock.unlock() }
                return body(self)
            }
        }
        let state = State()

        TrackerMockURLProtocol.register(host: host) { request in
            let path = request.url?.path ?? ""
            let body = Self.readBodyString(from: request)

            if path == "/api/oauth/token" {
                return state.withLock { s in
                    s.lastTokenBody = body
                    if body.contains("grant_type=refresh_token") {
                        s.sawRefreshGrant = true
                        return TrackerMockResponse(
                            statusCode: 200,
                            body: #"{"access_token":"kitsu-fresh-tok","refresh_token":"kitsu-fresh-ref","expires_in":3600,"token_type":"bearer"}"#
                        )
                    }
                    return TrackerMockResponse(
                        statusCode: 200,
                        body: #"{"access_token":"kitsu-expired-tok","refresh_token":"kitsu-old-ref","expires_in":3600,"token_type":"bearer"}"#
                    )
                }
            }

            let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
            if auth == "Bearer kitsu-expired-tok" && path == "/api/edge/library-entries" && request.httpMethod == "GET" {
                return TrackerMockResponse(statusCode: 401, body: #"{"errors":[{"title":"Unauthorized"}]}"#)
            }

            if path == "/api/edge/users" {
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"data":[{"id":"77","type":"users","attributes":{"name":"KitsuFan","avatar":{"medium":"https://media.kitsu.app/a.png"}}}]}"#
                )
            }

            if path == "/api/edge/manga" {
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"data":[{"id":"56355","type":"manga","attributes":{"slug":"sousou-no-frieren","canonicalTitle":"Sousou no Frieren","chapterCount":140,"status":"current","synopsis":"Elf mage","posterImage":{"medium":"https://media.kitsu.app/f.jpg"}}}]}"#
                )
            }

            if path == "/api/edge/library-entries" && request.httpMethod == "GET" {
                let exists = state.withLock { $0.hasEntry }
                if exists {
                    return TrackerMockResponse(
                        statusCode: 200,
                        body: #"{"data":[{"id":"le-1","type":"libraryEntries","attributes":{"status":"current","reconsuming":true,"progress":12,"ratingTwenty":17}}],"included":[{"id":"56355","type":"manga","attributes":{"chapterCount":140}}]}"#
                    )
                }
                return TrackerMockResponse(statusCode: 200, body: #"{"data":[]}"#)
            }

            if path == "/api/edge/library-entries" && request.httpMethod == "POST" {
                state.withLock {
                    $0.lastCreateBody = body
                    $0.hasEntry = true
                }
                return TrackerMockResponse(
                    statusCode: 201,
                    body: #"{"data":{"id":"le-1","type":"libraryEntries","attributes":{"status":"current","reconsuming":false,"progress":12,"ratingTwenty":17}}}"#
                )
            }

            if path == "/api/edge/library-entries/le-1" && request.httpMethod == "PATCH" {
                state.withLock { $0.lastPatchBody = body }
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"data":{"id":"le-1","type":"libraryEntries","attributes":{"status":"current","reconsuming":true,"progress":15,"ratingTwenty":18}}}"#
                )
            }

            return TrackerMockResponse(statusCode: 404, body: "{}")
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TrackerMockURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let tokenStore = InMemoryTrackerTokenStore()
        let kitsu = KitsuClient(
            tokenStore: tokenStore,
            apiBaseURL: URL(string: "https://\(host)/api/edge")!,
            tokenURL: URL(string: "https://\(host)/api/oauth/token")!,
            urlSession: session
        )

        let token = try await kitsu.login(username: "user+1@example.com", password: "p@ss+word&1=2#3")
        let capturedLoginBody = state.withLock { $0.lastTokenBody }
        #expect(capturedLoginBody.contains("grant_type=password"))
        #expect(capturedLoginBody.contains("password=p%40ss%2Bword%261%3D2%233"))
        #expect(capturedLoginBody.contains("username=user%2B1%40example.com"))

        let db = try DatabaseManager.makeInMemory()
        let trackerRepo = GRDBTrackerRepository(databaseManager: db)
        let manga = try await GRDBMangaRepository(databaseManager: db).upsertManga(
            Manga(sourceID: "fixture", url: "/m/kitsu", title: "Sousou no Frieren", isFavorite: true)
        )
        let coordinator = TrackerSyncCoordinator(
            trackerRepository: trackerRepo,
            tokenStore: tokenStore,
            clients: [.kitsu: kitsu],
            conflictPolicyProvider: { .keepHigher }
        )

        let account = try await coordinator.connectAccount(serviceID: .kitsu, token: token)
        #expect(account.username == "KitsuFan")
        #expect(account.userRemoteID == "77")

        let results = try await coordinator.search(serviceID: .kitsu, query: "Frieren")
        #expect(results.first?.remoteMediaID == "56355")
        #expect(results.first?.remoteURL == "https://kitsu.app/manga/sousou-no-frieren")

        // First bind triggers GET library-entries -> 401 -> automatic token refresh -> returns nil (no entry yet).
        var binding = try await coordinator.bind(mangaID: try #require(manga.id), result: results[0])
        #expect(try tokenStore.loadToken(for: .kitsu)?.accessToken == "kitsu-fresh-tok")
        #expect(state.withLock { $0.sawRefreshGrant } == true)

        // First push creates entry via POST with ratingTwenty = 17 for score 8.5.
        binding.lastChapterRead = 12
        binding.score = 8.5
        binding.status = .reading
        let created = try await coordinator.updateAndPush(binding: binding)
        #expect(created.syncState == .synced)
        #expect(created.score == 8.5)
        #expect(state.withLock { $0.lastCreateBody }.contains("\"ratingTwenty\":17"))

        // Second push patches existing entry with reconsuming = true for .rereading.
        var reread = created
        reread.status = .rereading
        reread.lastChapterRead = 15
        reread.score = 9.0
        let updated = try await coordinator.updateAndPush(binding: reread)
        #expect(updated.status == .rereading)
        #expect(updated.lastChapterRead == 15)
        #expect(updated.score == 9.0)
        #expect(state.withLock { $0.lastPatchBody }.contains("\"reconsuming\":true"))

        // Verify reconsuming round-trip on fetchEntry.
        let fetched = try await kitsu.fetchEntry(remoteMediaID: "56355")
        #expect(fetched?.status == .rereading)
        #expect(fetched?.score == 8.5)
        #expect(fetched?.totalChapters == 140)
    }

    @Test func mangaUpdatesLoginSearchBindAddUpdateAndRating() async throws {
        let host = "mu-\(UUID().uuidString.prefix(8).lowercased()).test"
        defer { TrackerMockURLProtocol.unregister(host: host) }

        final class State: @unchecked Sendable {
            private let lock = NSLock()
            var existsOnList = false
            var simulate412 = false
            var sawUserAgent = true
            var lastAddBody = ""
            var lastUpdateBody = ""
            var lastRatingBody = ""
            func withLock<T>(_ body: (State) -> T) -> T {
                lock.lock()
                defer { lock.unlock() }
                return body(self)
            }
        }
        let state = State()
        let muSeriesID = "66296374554"

        TrackerMockURLProtocol.register(host: host) { request in
            let ua = request.value(forHTTPHeaderField: "User-Agent") ?? ""
            if !ua.contains("Shiori/") {
                state.withLock { $0.sawUserAgent = false }
            }
            if state.withLock({ $0.simulate412 }) {
                return TrackerMockResponse(statusCode: 412, body: #"{"status":"exception","reason":"Five second delay"}"#)
            }

            let path = request.url?.path ?? ""
            let body = Self.readBodyString(from: request)

            if path == "/v1/account/login" && request.httpMethod == "PUT" {
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"status":"success","reason":"OK","context":{"session_token":"mu-sess-123"}}"#
                )
            }
            if path == "/v1/account/profile" {
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"user_id":42,"username":"MUFan","avatar":{"url":"https://cdn.mangaupdates.com/av.png"}}"#
                )
            }
            if path == "/v1/series/search" && request.httpMethod == "POST" {
                return TrackerMockResponse(
                    statusCode: 200,
                    body: #"{"total_hits":1,"results":[{"record":{"series_id":66296374554,"title":"Sousou no Frieren","url":"https://www.mangaupdates.com/series/ugf5dzu/sousou-no-frieren","type":"Manga","latest_chapter":139,"image":{"url":{"thumb":"https://cdn.mangaupdates.com/thumb.jpg"}}}}]}"#
                )
            }
            if path == "/v1/lists/series/\(muSeriesID)" && request.httpMethod == "GET" {
                if state.withLock({ $0.existsOnList }) {
                    return TrackerMockResponse(
                        statusCode: 200,
                        body: #"{"series":{"id":66296374554,"title":"Sousou no Frieren"},"list_id":4,"status":{"chapter":20}}"#
                    )
                }
                return TrackerMockResponse(statusCode: 404, body: "{}")
            }
            if path == "/v1/lists/series" && request.httpMethod == "POST" {
                state.withLock {
                    $0.lastAddBody = body
                    $0.existsOnList = true
                }
                return TrackerMockResponse(statusCode: 200, body: #"{"status":"success","reason":"OK"}"#)
            }
            if path == "/v1/lists/series/update" && request.httpMethod == "POST" {
                state.withLock { $0.lastUpdateBody = body }
                return TrackerMockResponse(statusCode: 200, body: #"{"status":"success","reason":"OK"}"#)
            }
            if path == "/v1/series/\(muSeriesID)/rating" {
                if request.httpMethod == "PUT" {
                    state.withLock { $0.lastRatingBody = body }
                    return TrackerMockResponse(statusCode: 200, body: #"{"status":"success","reason":"OK"}"#)
                }
                return TrackerMockResponse(statusCode: 200, body: #"{"rating":8.5}"#)
            }
            return TrackerMockResponse(statusCode: 404, body: "{}")
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TrackerMockURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let tokenStore = InMemoryTrackerTokenStore()
        let mu = MangaUpdatesClient(
            tokenStore: tokenStore,
            apiBaseURL: URL(string: "https://\(host)/v1")!,
            urlSession: session
        )

        // Verify list ID mappings 0..4.
        #expect(MangaUpdatesClient.mapStatus(fromListID: 0) == .reading)
        #expect(MangaUpdatesClient.mapStatus(fromListID: 1) == .planToRead)
        #expect(MangaUpdatesClient.mapStatus(fromListID: 2) == .completed)
        #expect(MangaUpdatesClient.mapStatus(fromListID: 3) == .dropped)
        #expect(MangaUpdatesClient.mapStatus(fromListID: 4) == .onHold)

        let token = try await mu.login(username: "MUFan", password: "secret")
        #expect(token.accessToken == "mu-sess-123")
        try tokenStore.saveToken(token, for: .mangaupdates)

        let account = try await mu.fetchCurrentUser()
        #expect(account.username == "MUFan")
        #expect(account.userRemoteID == "42")

        let results = try await mu.search(query: "Frieren")
        #expect(results.first?.remoteMediaID == muSeriesID)
        #expect(results.first?.totalChapters == 139)

        // First update sees 404 on GET /lists/series/{id} -> adds via POST /lists/series with array body.
        _ = try await mu.updateEntry(
            TrackerEntryUpdate(remoteMediaID: muSeriesID, status: .onHold, lastChapterRead: 20, score: 8.5)
        )
        let addBody = state.withLock { $0.lastAddBody }
        #expect(addBody.hasPrefix("["))
        #expect(addBody.contains("66296374554"))
        #expect(addBody.contains("\"list_id\":4"))
        #expect(state.withLock { $0.lastRatingBody }.contains("8.5"))

        // Second update sees 200 on GET /lists/series/{id} -> updates via POST /lists/series/update.
        _ = try await mu.updateEntry(
            TrackerEntryUpdate(remoteMediaID: muSeriesID, status: .completed, lastChapterRead: 139, score: 9.2)
        )
        let updateBody = state.withLock { $0.lastUpdateBody }
        #expect(updateBody.hasPrefix("["))
        #expect(updateBody.contains("\"list_id\":2"))

        // fetchEntry reads list item + rating.
        let entry = try await mu.fetchEntry(remoteMediaID: muSeriesID)
        #expect(entry?.status == .onHold)
        #expect(entry?.lastChapterRead == 20)
        #expect(entry?.score == 8.5)
        #expect(state.withLock { $0.sawUserAgent } == true)

        // HTTP 412 maps to TrackerError.rateLimited.
        state.withLock { $0.simulate412 = true }
        await #expect(throws: TrackerError.rateLimited) {
            _ = try await mu.search(query: "Frieren")
        }
    }
}
