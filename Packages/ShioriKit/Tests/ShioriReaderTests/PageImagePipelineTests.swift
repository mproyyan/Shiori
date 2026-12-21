import Foundation
import Testing
@testable import ShioriCore
@testable import ShioriReader

private struct CorruptPageSource: PageSource {
    func loadPages() async throws -> [Page] {
        [Page(index: 0, imageURL: "corrupt://0")]
    }
    func loadImageData(for page: Page) async throws -> Data {
        Data("<html>blocked</html>".utf8)
    }
    func refreshPageList() async throws -> [Page] { try await loadPages() }
}

@Suite("PageImagePipeline")
struct PageImagePipelineTests {
    @Test("Prefetches sliding window [i-1 ... i+4] and purges off-window entries on memory warning")
    func preloadWindowAndMemoryWarning() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "ShioriPipelineTest-\(UUID().uuidString)")
        let cacheDir = FileManager.default.temporaryDirectory.appending(path: "ShioriPipelineCache-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            try? FileManager.default.removeItem(at: cacheDir)
        }

        let manga = Manga(id: 1, sourceID: "fixture", url: "/1", title: "Pipeline Test")
        let chapter = Chapter(id: 99, mangaID: 1, url: "/1/99", name: "Ch 1", totalPages: 10)
        let source = LocalFixturePageSource(manga: manga, chapter: chapter, outputDirectory: tempDir)
        let pages = try await source.loadPages()

        let diskCache = DiskLRUCache(directoryURL: cacheDir, maxBytes: 50 * 1024 * 1024)
        let pipeline = PageImagePipeline(memoryLimitBytes: 100 * 1024 * 1024, diskCache: diskCache)

        await pipeline.updatePreloadWindow(around: 2, pages: pages, chapterID: 99, source: source, maxPixelSize: 256)
        try? await Task.sleep(for: .milliseconds(600))

        let key1 = PageCacheKey(chapterID: 99, pageIndex: 1, contentID: pages[1].imageURL ?? "")
        let key2 = PageCacheKey(chapterID: 99, pageIndex: 2, contentID: pages[2].imageURL ?? "")
        let key6 = PageCacheKey(chapterID: 99, pageIndex: 6, contentID: pages[6].imageURL ?? "")

        #expect(await pipeline.isInMemory(key: key1))
        #expect(await pipeline.isInMemory(key: key2))
        #expect(await pipeline.isInMemory(key: key6))

        // Memory warning around index 2 keeps [1, 2, 3] and evicts 6.
        await pipeline.handleMemoryWarning(keepingAround: 2, chapterID: 99)
        #expect(await pipeline.isInMemory(key: key1))
        #expect(await pipeline.isInMemory(key: key2))
        #expect(await pipeline.isInMemory(key: key6) == false)

        await pipeline.clearCaches()
    }

    @Test("Rejects corrupt HTML payload and never caches it")
    func rejectsCorruptPayload() async throws {
        let cacheDir = FileManager.default.temporaryDirectory.appending(path: "ShioriCorruptCache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let diskCache = DiskLRUCache(directoryURL: cacheDir, maxBytes: 1024 * 1024)
        let pipeline = PageImagePipeline(memoryLimitBytes: 1024 * 1024, diskCache: diskCache)
        let source = CorruptPageSource()
        let page = Page(index: 0, imageURL: "corrupt://0")

        await #expect(throws: PagePipelineError.invalidImageData(pageIndex: 0)) {
            _ = try await pipeline.loadImage(chapterID: 1, page: page, source: source)
        }
        let key = PageCacheKey(chapterID: 1, pageIndex: 0, contentID: "corrupt://0")
        #expect(await pipeline.isInMemory(key: key) == false)
        #expect(await diskCache.read(key: key) == nil)
    }
}
