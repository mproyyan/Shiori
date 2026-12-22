import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShioriCore
@testable import ShioriReader

private struct SyntheticTallStripPageSource: PageSource {
    let pngData: Data
    let pageCount: Int

    func loadPages() async throws -> [Page] {
        (0..<pageCount).map { Page(index: $0, imageURL: "tall://\($0)") }
    }
    func loadImageData(for page: Page) async throws -> Data { pngData }
    func refreshPageList() async throws -> [Page] { try await loadPages() }
}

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

    @Test("Loads, caches, preloads, and evicts sliced webtoon strips")
    func webtoonSlicesPipelineAndMemoryWarning() async throws {
        let cacheDir = FileManager.default.temporaryDirectory.appending(path: "ShioriWebtoonCache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let ctx = try #require(CGContext(
            data: nil,
            width: 400,
            height: 2600,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))
        ctx.setFillColor(red: 0.9, green: 0.4, blue: 0.2, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 2600))
        let image = try #require(ctx.makeImage())
        let data = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))

        let source = SyntheticTallStripPageSource(pngData: data as Data, pageCount: 6)
        let pages = try await source.loadPages()
        let diskCache = DiskLRUCache(directoryURL: cacheDir, maxBytes: 50 * 1024 * 1024)
        let pipeline = PageImagePipeline(memoryLimitBytes: 100 * 1024 * 1024, diskCache: diskCache)

        let slices = try await pipeline.loadWebtoonSlices(
            chapterID: 7,
            page: pages[0],
            source: source,
            targetMaxWidthPixels: 2048,
            sliceHeightPixels: 1024
        )
        #expect(slices.count == 3)
        #expect(slices.map(\.height) == [1024, 1024, 552])
        #expect(slices.allSatisfy { $0.width == 400 })

        await pipeline.updateWebtoonPreloadWindow(
            around: 1,
            pages: pages,
            chapterID: 7,
            source: source,
            targetMaxWidthPixels: 2048,
            sliceHeightPixels: 1024
        )
        try? await Task.sleep(for: .milliseconds(500))

        let k0 = PageCacheKey(chapterID: 7, pageIndex: 0, contentID: pages[0].imageURL ?? "")
        let k1 = PageCacheKey(chapterID: 7, pageIndex: 1, contentID: pages[1].imageURL ?? "")
        let k4 = PageCacheKey(chapterID: 7, pageIndex: 4, contentID: pages[4].imageURL ?? "")
        #expect(await pipeline.isWebtoonInMemory(key: k0))
        #expect(await pipeline.isWebtoonInMemory(key: k1))
        #expect(await pipeline.isWebtoonInMemory(key: k4))

        await pipeline.handleMemoryWarning(keepingAround: 1, chapterID: 7)
        #expect(await pipeline.isWebtoonInMemory(key: k0))
        #expect(await pipeline.isWebtoonInMemory(key: k1))
        #expect(await pipeline.isWebtoonInMemory(key: k4) == false)

        await pipeline.clearCaches()
    }
}
