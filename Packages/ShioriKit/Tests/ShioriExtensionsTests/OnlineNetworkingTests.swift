import Foundation
import ShioriCore
import ShioriExtensions
import ShioriJSRuntime
import ShioriPersistence
import ShioriReader
import Testing

@Suite("Milestone 6 Online Networking")
struct OnlineNetworkingTests {
    @Test func cookieStoreIsolatesPersistsAndClearsPerSource() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriCookieTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SourceCookieStore(storageDirectory: dir)
        let url = URL(string: "https://example.test/manga")!
        let cookieA = try #require(HTTPCookie(properties: [
            .domain: "example.test",
            .path: "/",
            .name: "session",
            .value: "alpha-value"
        ]))

        store.syncCookies([cookieA], for: "source.a")
        #expect(store.cookies(for: url, sourceID: "source.a").first?.value == "alpha-value")
        #expect(store.cookies(for: url, sourceID: "source.b").isEmpty)

        // Reload from disk via a fresh SourceCookieStore instance.
        let reloaded = SourceCookieStore(storageDirectory: dir)
        #expect(reloaded.cookies(for: url, sourceID: "source.a").first?.value == "alpha-value")

        reloaded.clearCookies(for: "source.a")
        #expect(reloaded.cookies(for: url, sourceID: "source.a").isEmpty)
    }

    @Test func cookieStorePersistsVerifiedUserAgentAndClearanceCookieForSearchURL() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "ShioriUACookieTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SourceCookieStore(storageDirectory: dir)
        let webViewUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1"
        let searchURL = URL(string: "https://comick.live/api/search?q=naruto")!
        let clearance = try #require(HTTPCookie(properties: [
            .domain: ".comick.live",
            .path: "/",
            .name: "cf_clearance",
            .value: "clearance-token",
            .secure: "TRUE",
            .expires: Date().addingTimeInterval(3600)
        ]))

        store.syncCookies([clearance], for: "en.comick")
        store.setUserAgent(webViewUA, for: "en.comick")

        let reloaded = SourceCookieStore(storageDirectory: dir)
        #expect(reloaded.userAgent(for: "en.comick") == webViewUA)
        #expect(reloaded.cookies(for: searchURL, sourceID: "en.comick").contains { $0.name == "cf_clearance" && $0.value == "clearance-token" })

        reloaded.clearCookies(for: "en.comick")
        #expect(reloaded.userAgent(for: "en.comick") == nil)
        #expect(reloaded.cookies(for: searchURL, sourceID: "en.comick").isEmpty)
    }

    @Test func healthTrackerTransitionsAcrossStates() async {
        let tracker = SourceHealthTracker(windowSize: 10)
        let id = "en.health"

        #expect(await tracker.status(for: id) == .unknown)

        await tracker.recordSuccess(sourceID: id)
        await tracker.recordSuccess(sourceID: id)
        #expect(await tracker.status(for: id) == .healthy)

        await tracker.recordFailure(sourceID: id, error: .challengeRequired(url: URL(string: "https://example.test")))
        #expect(await tracker.status(for: id) == .challengeRequired)

        await tracker.recordFailure(sourceID: id, error: .offline)
        await tracker.recordFailure(sourceID: id, error: .timeout)
        await tracker.recordFailure(sourceID: id, error: .httpStatus(code: 503, message: nil))
        #expect(await tracker.status(for: id) == .unreachable)

        await tracker.reset(sourceID: id)
        for _ in 0..<5 {
            await tracker.recordSuccess(sourceID: id)
        }
        #expect(await tracker.status(for: id) == .healthy)
    }

    @Test func errorClassifierDetectsChallengeRateLimitAndOffline() {
        #expect(SourceErrorClassifier.classify(URLError(.notConnectedToInternet)) == .offline)
        #expect(SourceErrorClassifier.classify(URLError(.timedOut)) == .timeout)
        #expect(SourceErrorClassifier.classify(RuntimeError.timeout(seconds: 15)) == .timeout)
        let challengedURL = URL(string: "https://comick.live/api/search?q=naruto")!
        let baseURL = URL(string: "https://comick.live")!
        #expect(
            SourceErrorClassifier.classify(
                RuntimeError.challengeRequired(url: challengedURL, statusCode: 403),
                requestURL: baseURL
            ) == .challengeRequired(url: challengedURL)
        )
        #expect(
            SourceErrorClassifier.isChallengeResponse(
                statusCode: 403,
                headers: ["cf-mitigated": "challenge"],
                bodyPreview: nil
            ) == true
        )
        #expect(
            SourceErrorClassifier.isChallengeResponse(
                statusCode: 503,
                headers: [:],
                bodyPreview: "<html><title>Just a moment...</title></html>"
            ) == true
        )
        #expect(
            SourceErrorClassifier.isChallengeResponse(
                statusCode: 404,
                headers: ["cf-mitigated": "challenge"],
                bodyPreview: "Just a moment..."
            ) == false
        )
    }

    @Test func remotePageSourceSendsHeadersAndRetriesOnceOn403Expiry() async throws {
        let host = ExtTestHarness.uniqueHost(prefix: "pagesrc")
        defer { ExtensionMockURLProtocol.unregister(host: host) }

        final class State: @unchecked Sendable {
            private let lock = NSLock()
            var imageRequests = 0
            var lastReferer: String?
            var lastCookie: String?
            var returnHTML = false

            func record(referer: String?, cookie: String?) -> (count: Int, returnHTML: Bool) {
                lock.lock()
                imageRequests += 1
                lastReferer = referer
                lastCookie = cookie
                let result = (imageRequests, returnHTML)
                lock.unlock()
                return result
            }
            func setReturnHTML(_ value: Bool) {
                lock.lock()
                returnHTML = value
                lock.unlock()
            }
        }
        let state = State()
        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])

        ExtensionMockURLProtocol.register(host: host) { request in
            let snap = state.record(
                referer: request.value(forHTTPHeaderField: "Referer"),
                cookie: request.value(forHTTPHeaderField: "Cookie")
            )
            if snap.returnHTML {
                return ExtMockResponse(statusCode: 200, headers: ["Content-Type": "text/html"], string: "<html>blocked</html>")
            }
            if snap.count == 1 {
                return ExtMockResponse(statusCode: 403, string: "expired")
            }
            return ExtMockResponse(statusCode: 200, headers: ["Content-Type": "image/png"], body: pngBytes)
        }

        final class MockPageClient: SourceClient, @unchecked Sendable {
            let sourceID = "en.pagesrc"
            private let host: String
            private let lock = NSLock()
            private var callCount = 0

            init(host: String) { self.host = host }

            var pageListCalls: Int {
                lock.lock()
                defer { lock.unlock() }
                return callCount
            }

            func getPopularManga(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
            func getLatestUpdates(page: Int) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
            func searchManga(query: String, page: Int, filters: [FilterValue]) async throws -> MangaPageDTO { .init(entries: [], hasNextPage: false) }
            func getMangaDetails(mangaURL: String) async throws -> RemoteMangaDTO { .init(url: mangaURL, title: "Demo") }
            func getChapterList(mangaURL: String) async throws -> [RemoteChapterDTO] { [] }
            private func nextToken() -> Int {
                lock.lock()
                defer { lock.unlock() }
                callCount += 1
                return callCount
            }

            func getPageList(chapterURL: String) async throws -> [RemotePageDTO] {
                let token = nextToken()
                return [RemotePageDTO(index: 0, imageURL: "https://\(host)/img.png?t=\(token)")]
            }
            func getImageRequest(page: RemotePageDTO) async throws -> ImageRequestDTO {
                ImageRequestDTO(url: page.imageURL ?? "", headers: ["Referer": "https://\(host)/"])
            }
            func getFilterList() async throws -> [FilterDefinition] { [] }
        }

        let cookieStore = SourceCookieStore()
        cookieStore.syncCookies(
            [HTTPCookie(properties: [.domain: host, .path: "/", .name: "tok", .value: "cookie123"])!],
            for: "en.pagesrc"
        )
        let httpSession = SourceHTTPSession(
            cookieStore: cookieStore,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0),
            urlSession: ExtTestHarness.makeSession(),
            resolveDNSForSSRF: false
        )
        let client = MockPageClient(host: host)
        let pageSource = RemotePageSource(client: client, chapterURL: "/ch/1", httpSession: httpSession)

        let pages = try await pageSource.loadPages()
        let data = try await pageSource.loadImageData(for: pages[0])
        #expect(data == pngBytes)
        #expect(client.pageListCalls == 2) // initial + 1 expiry refresh retry
        #expect(state.lastReferer == "https://\(host)/")
        #expect(state.lastCookie?.contains("tok=cookie123") == true)

        state.setReturnHTML(true)
        await #expect(throws: SourceError.invalidImageData) {
            _ = try await pageSource.loadImageData(for: pages[0])
        }
    }

    @Test func sourceHTTPSessionOverridesUserAgentWithVerifiedWebViewUA() async throws {
        let host = ExtTestHarness.uniqueHost(prefix: "sessionua")
        defer { ExtensionMockURLProtocol.unregister(host: host) }

        final class HeaderBox: @unchecked Sendable {
            private let lock = NSLock()
            var userAgent: String?
            func set(_ ua: String?) {
                lock.lock()
                userAgent = ua
                lock.unlock()
            }
            func get() -> String? {
                lock.lock()
                defer { lock.unlock() }
                return userAgent
            }
        }
        let box = HeaderBox()
        ExtensionMockURLProtocol.register(host: host) { request in
            box.set(request.value(forHTTPHeaderField: "User-Agent"))
            return ExtMockResponse(statusCode: 200, string: "ok")
        }

        let cookieStore = SourceCookieStore()
        let webViewUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Safari/604.1"
        cookieStore.setUserAgent(webViewUA, for: "en.sessionua")

        let httpSession = SourceHTTPSession(
            cookieStore: cookieStore,
            rateLimiter: PerSourceRateLimiter(minIntervalSeconds: 0),
            urlSession: ExtTestHarness.makeSession(),
            resolveDNSForSSRF: false
        )
        let url = URL(string: "https://\(host)/img.png")!
        _ = try await httpSession.fetchData(
            url: url,
            headers: ["User-Agent": "Shiori/1.0 (Extension)"],
            sourceID: "en.sessionua"
        )
        #expect(box.get() == webViewUA)
    }

    @Test func officialRepositoryURLConstantAndCompositeFactory() async throws {
        #expect(ExtensionDefaults.officialRepositoryURL == "https://mproyyan.github.io/Shiori-Extensions/index.min.json")

        let db = try DatabaseManager.makeInMemory()
        let extRepo = GRDBInstalledExtensionRepository(databaseManager: db)
        let runtime = JSRuntimeManager()
        let installer = ExtensionInstaller(installedRepository: extRepo, runtimeManager: runtime)
        let registry = SourceClientRegistry(installer: installer, installedRepository: extRepo)
        let cookieStore = SourceCookieStore()
        let httpSession = SourceHTTPSession(cookieStore: cookieStore)
        let composite = CompositePageSourceFactory(
            localFactory: LocalFixturePageSourceFactory(),
            clientRegistry: registry,
            httpSession: httpSession
        )

        let localManga = Manga(id: 1, sourceID: "fixture", url: "/m/1", title: "Local Demo")
        let localChapter = Chapter(id: 1, mangaID: 1, url: "/c/1", name: "Ch 1", chapterNumber: 1, dateFetched: .now)
        let localSource = try await composite.makePageSource(for: localManga, chapter: localChapter)
        #expect(localSource is LocalFixturePageSource)

        let onlineManga = Manga(id: 2, sourceID: "en.missing", url: "/m/2", title: "Online Demo")
        let onlineChapter = Chapter(id: 2, mangaID: 2, url: "/c/2", name: "Ch 1", chapterNumber: 1, dateFetched: .now)
        await #expect(throws: SourceError.sourceUnavailable(sourceID: "en.missing")) {
            _ = try await composite.makePageSource(for: onlineManga, chapter: onlineChapter)
        }
    }
}
