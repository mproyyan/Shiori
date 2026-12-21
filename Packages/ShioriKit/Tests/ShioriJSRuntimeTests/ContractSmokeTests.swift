import Foundation
import ShioriCore
import ShioriJSRuntime
import Testing

@Suite("API v1.0 Contract Smoke Tests")
struct ContractSmokeTests {
    @Test func allEightSourceClientMethodsExecuteEndToEnd() async throws {
        let host = TestFixtures.uniqueHost(prefix: "contract")
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { request in
            let path = request.url?.path ?? "/"
            switch path {
            case "/popular":
                return MockHTTPStub(body: """
                <html><body>
                  <div class="manga"><a href="/manga/1" class="title">Shiori Chronicles</a><img src="/img/1.jpg"/></div>
                  <div class="manga"><a href="/manga/2" class="title">Bookmarks of Dawn</a><img src="/img/2.jpg"/></div>
                  <a class="next" href="/popular?page=2">Next</a>
                </body></html>
                """)
            case "/latest":
                return MockHTTPStub(body: """
                <html><body>
                  <div class="manga"><a href="/manga/3" class="title">Latest Volume</a><img src="/img/3.jpg"/></div>
                </body></html>
                """)
            case "/search":
                let q = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "q" })?.value ?? ""
                return MockHTTPStub(body: """
                <html><body>
                  <div class="manga"><a href="/manga/99" class="title">Match: \(q)</a><img src="/img/99.jpg"/></div>
                </body></html>
                """)
            case "/manga/1":
                return MockHTTPStub(body: """
                <html><body>
                  <h1>Shiori Chronicles</h1>
                  <div class="author">A. Reader</div>
                  <div class="artist">B. Artist</div>
                  <p class="desc">A native iOS manga tale.</p>
                  <span class="genre">Fantasy</span>
                  <span class="genre">Slice of Life</span>
                  <span class="status">ongoing</span>
                  <img class="cover" src="/covers/1.png"/>
                  <ul class="chapters">
                    <li><a href="/chapter/101" data-num="2">Chapter 2</a><span class="scan">ShioriScans</span></li>
                    <li><a href="/chapter/100" data-num="1">Chapter 1</a><span class="scan">ShioriScans</span></li>
                  </ul>
                </body></html>
                """)
            case "/chapter/100":
                return MockHTTPStub(
                    headers: ["Content-Type": "application/json"],
                    body: #"{"pages":["https://\#(host)/cdn/p1.webp","https://\#(host)/cdn/p2.webp"]}"#
                )
            default:
                return MockHTTPStub(statusCode: 404, body: "not found")
            }
        }

        let script = """
        const BASE = "https://\(host)";

        function parseList(html) {
          const doc = ShioriHost.html.parse(html, BASE);
          const cards = ShioriHost.html.select(doc, ".manga");
          const entries = cards.map((card) => {
            const link = ShioriHost.html.selectFirst(card, "a.title");
            const img = ShioriHost.html.selectFirst(card, "img");
            return {
              url: ShioriHost.html.attr(link, "href"),
              title: ShioriHost.html.text(link),
              thumbnailUrl: ShioriHost.html.absUrl(img, "src")
            };
          });
          const hasNextPage = ShioriHost.html.selectFirst(doc, "a.next") !== null;
          return { entries, hasNextPage };
        }

        globalThis.ShioriExtension = {
          getPopularManga: async function(page) {
            const res = await ShioriHost.http.request({ url: `${BASE}/popular?page=${page}` });
            return parseList(res.body);
          },
          getLatestUpdates: async function(page) {
            const res = await fetch(`${BASE}/latest?page=${page}`);
            return parseList(await res.text());
          },
          searchManga: async function(query, page, filters) {
            const url = new URL("/search", BASE);
            url.searchParams.set("q", query);
            url.searchParams.set("page", String(page));
            ShioriHost.storage.set("lastFilterCount", String(filters.length));
            const res = await ShioriHost.http.request({ url: url.href });
            return parseList(res.body);
          },
          getMangaDetails: async function(mangaUrl) {
            const res = await ShioriHost.http.request({ url: new URL(mangaUrl, BASE).href });
            const doc = ShioriHost.html.parse(res.body, BASE);
            const genres = ShioriHost.html.select(doc, ".genre").map((id) => ShioriHost.html.text(id));
            return {
              url: mangaUrl,
              title: ShioriHost.html.text(ShioriHost.html.selectFirst(doc, "h1")),
              author: ShioriHost.html.text(ShioriHost.html.selectFirst(doc, ".author")),
              artist: ShioriHost.html.text(ShioriHost.html.selectFirst(doc, ".artist")),
              description: ShioriHost.html.text(ShioriHost.html.selectFirst(doc, ".desc")),
              genres: genres,
              status: ShioriHost.html.text(ShioriHost.html.selectFirst(doc, ".status")),
              thumbnailUrl: ShioriHost.html.absUrl(ShioriHost.html.selectFirst(doc, "img.cover"), "src")
            };
          },
          getChapterList: async function(mangaUrl) {
            const res = await ShioriHost.http.request({ url: new URL(mangaUrl, BASE).href });
            const doc = ShioriHost.html.parse(res.body, BASE);
            return ShioriHost.html.select(doc, ".chapters li").map((li) => {
              const a = ShioriHost.html.selectFirst(li, "a");
              const scan = ShioriHost.html.selectFirst(li, ".scan");
              return {
                url: ShioriHost.html.attr(a, "href"),
                name: ShioriHost.html.text(a),
                chapterNumber: Number(ShioriHost.html.attr(a, "data-num")),
                scanlator: scan ? ShioriHost.html.text(scan) : null,
                dateUploaded: "2026-01-15T12:00:00Z"
              };
            });
          },
          getPageList: async function(chapterUrl) {
            const res = await fetch(new URL(chapterUrl, BASE).href);
            const data = await res.json();
            return data.pages.map((imgUrl, index) => ({
              index: index,
              imageUrl: imgUrl
            }));
          },
          getImageRequest: async function(page) {
            const sig = ShioriHost.crypto.sha256(page.imageUrl || "");
            return {
              url: page.imageUrl,
              headers: { "Referer": BASE, "X-Sig": sig.slice(0, 8) }
            };
          },
          getFilterList: async function() {
            return [
              { type: "header", name: "Filters" },
              { type: "separator" },
              { type: "checkbox", key: "completed", name: "Completed Only", defaultValue: false },
              { type: "sort", key: "sort", name: "Sort By", options: ["Popular", "Latest"], defaultIndex: 0, defaultAscending: false }
            ];
          }
        };
        """

        let runtime = JSRuntimeManager(configuration: TestFixtures.makeConfig())
        let manifest = TestFixtures.makeManifest(id: "contract.smoke", baseURL: "https://\(host)")
        try await runtime.load(manifest: manifest, script: script)
        let client = await runtime.makeClient(for: manifest.id)

        // 1. getPopularManga
        let popular = try await client.getPopularManga(page: 1)
        #expect(popular.hasNextPage == true)
        #expect(popular.entries.count == 2)
        #expect(popular.entries[0].title == "Shiori Chronicles")
        #expect(popular.entries[0].thumbnailURL == "https://\(host)/img/1.jpg")

        // 2. getLatestUpdates
        let latest = try await client.getLatestUpdates(page: 1)
        #expect(latest.hasNextPage == false)
        #expect(latest.entries.first?.title == "Latest Volume")

        // 3. searchManga
        let search = try await client.searchManga(
            query: "shiori",
            page: 1,
            filters: [.checkbox(key: "completed", value: true)]
        )
        #expect(search.entries.first?.title == "Match: shiori")

        // 4. getMangaDetails
        let details = try await client.getMangaDetails(mangaURL: "/manga/1")
        #expect(details.title == "Shiori Chronicles")
        #expect(details.author == "A. Reader")
        #expect(details.artist == "B. Artist")
        #expect(details.genres == ["Fantasy", "Slice of Life"])
        #expect(details.status == .ongoing)
        #expect(details.thumbnailURL == "https://\(host)/covers/1.png")

        // 5. getChapterList
        let chapters = try await client.getChapterList(mangaURL: "/manga/1")
        #expect(chapters.count == 2)
        #expect(chapters[0].chapterNumber == 2)
        #expect(chapters[1].url == "/chapter/100")
        #expect(chapters[1].scanlator == "ShioriScans")

        // 6. getPageList
        let pages = try await client.getPageList(chapterURL: "/chapter/100")
        #expect(pages.count == 2)
        #expect(pages[0].index == 0)
        #expect(pages[0].imageURL == "https://\(host)/cdn/p1.webp")

        // 7. getImageRequest
        let imgReq = try await client.getImageRequest(page: pages[0])
        #expect(imgReq.url == "https://\(host)/cdn/p1.webp")
        #expect(imgReq.headers["Referer"] == "https://\(host)")
        #expect(imgReq.headers["X-Sig"]?.count == 8)

        // 8. getFilterList
        let filters = try await client.getFilterList()
        #expect(filters.count == 4)
        #expect(filters[0] == .header(name: "Filters"))
        #expect(filters[1] == .separator)

        // Ensure zero leaked DOM handles after all 8 calls.
        let domCounts = await runtime.activeDOMCounts(for: manifest.id)
        #expect(domCounts?.documents == 0)
        #expect(domCounts?.elements == 0)

        await runtime.unload(extensionID: manifest.id)
    }
}
