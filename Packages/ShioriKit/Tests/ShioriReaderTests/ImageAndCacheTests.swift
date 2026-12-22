import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShioriCore
@testable import ShioriReader

@Suite("ImageMagicValidator, ImageDecoder & DiskLRUCache")
struct ImageAndCacheTests {
    @Test("Validates image magic bytes and rejects HTML/block pages")
    func magicBytesValidation() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01])
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D])
        let webp = Data([0x52, 0x49, 0x46, 0x46, 0x20, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50])
        let html = Data("<html><body>403 Forbidden</body></html>".utf8)

        #expect(ImageMagicValidator.isValidImage(data: jpeg))
        #expect(ImageMagicValidator.isValidImage(data: png))
        #expect(ImageMagicValidator.isValidImage(data: webp))
        #expect(!ImageMagicValidator.isValidImage(data: html))
        #expect(!ImageMagicValidator.isValidImage(data: Data()))
    }

    @Test("ImageDecoder reads dimensions and downsamples fixture PNG cleanly")
    func decoderDownsampling() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "ShioriDecoderTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manga = Manga(id: 1, sourceID: "fixture", url: "/1", title: "Demo")
        let chapter = Chapter(id: 1, mangaID: 1, url: "/1/1", name: "Ch 1", totalPages: 6)
        let source = LocalFixturePageSource(manga: manga, chapter: chapter, outputDirectory: tempDir)
        let pages = try await source.loadPages()
        let bytes = try await source.loadImageData(for: pages[0])

        let size = try #require(ImageDecoder.readPixelSize(from: bytes))
        #expect(size.width == 1000)
        #expect(size.height == 1480)

        let thumb = try #require(ImageDecoder.decodeThumbnail(from: bytes, maxPixelSize: 400))
        #expect(max(thumb.width, thumb.height) <= 400)

        // Wide spread on page index 3 (page 4).
        let spreadBytes = try await source.loadImageData(for: pages[3])
        let spreadSize = try #require(ImageDecoder.readPixelSize(from: spreadBytes))
        #expect(spreadSize.width > spreadSize.height)
    }

    @Test("DiskLRUCache stores, retrieves, and evicts oldest entries past byte cap")
    func diskLRUEviction() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "ShioriLRUTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = DiskLRUCache(directoryURL: tempDir, maxBytes: 250)
        let k1 = PageCacheKey(chapterID: 1, pageIndex: 0)
        let k2 = PageCacheKey(chapterID: 1, pageIndex: 1)
        let k3 = PageCacheKey(chapterID: 1, pageIndex: 2)

        await cache.write(Data(repeating: 1, count: 100), for: k1)
        try? await Task.sleep(for: .milliseconds(25))
        await cache.write(Data(repeating: 2, count: 100), for: k2)
        try? await Task.sleep(for: .milliseconds(25))
        await cache.write(Data(repeating: 3, count: 100), for: k3)

        #expect(await cache.totalSizeBytes() <= 250)
        #expect(await cache.read(key: k1) == nil)
        #expect(await cache.read(key: k2) != nil)
        #expect(await cache.read(key: k3) != nil)
    }

    @Test("decodeForWebtoon preserves native width on tall strips and slices into bounded bands")
    func webtoonVerticalSlicing() throws {
        // 1. Tall strip (800 x 6200): must keep 800px width across 4 slices totaling 6200px height.
        let tallPNG = try Self.makeSyntheticPNG(width: 800, height: 6200)
        let tallSlices = ImageDecoder.decodeForWebtoon(
            from: tallPNG,
            targetMaxWidthPixels: 2048,
            sliceHeightPixels: 2048
        )
        #expect(tallSlices.count == 4)
        #expect(tallSlices.map(\.height) == [2048, 2048, 2048, 56])
        #expect(tallSlices.allSatisfy { $0.width == 800 })
        #expect(tallSlices.reduce(0) { $0 + $1.height } == 6200)

        // Contrast with thumbnail decode, which severely shrinks width.
        let shrunkThumb = try #require(ImageDecoder.decodeThumbnail(from: tallPNG, maxPixelSize: 3200))
        #expect(shrunkThumb.width < 500)

        // 2. Wide tall strip (3000 x 4500) with targetMaxWidthPixels 1500 -> downscales width to 1500 and slices.
        let widePNG = try Self.makeSyntheticPNG(width: 3000, height: 4500)
        let wideSlices = ImageDecoder.decodeForWebtoon(
            from: widePNG,
            targetMaxWidthPixels: 1500,
            sliceHeightPixels: 1024
        )
        #expect(wideSlices.count > 1)
        #expect(wideSlices.allSatisfy { $0.width <= 1500 && $0.height <= 1024 })
        let totalWideHeight = wideSlices.reduce(0) { $0 + $1.height }
        #expect((2240...2260).contains(totalWideHeight))

        // 3. Normal page (1000 x 1480) stays as a single unsliced image at full resolution.
        let normalPNG = try Self.makeSyntheticPNG(width: 1000, height: 1480)
        let normalSlices = ImageDecoder.decodeForWebtoon(
            from: normalPNG,
            targetMaxWidthPixels: 2048,
            sliceHeightPixels: 2048
        )
        #expect(normalSlices.count == 1)
        #expect(normalSlices[0].width == 1000)
        #expect(normalSlices[0].height == 1480)
    }

    private static func makeSyntheticPNG(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let ctx = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ))
        ctx.setFillColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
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
        return data as Data
    }
}
