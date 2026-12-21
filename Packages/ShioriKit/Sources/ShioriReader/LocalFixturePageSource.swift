import CoreGraphics
import CoreText
import Foundation
import ImageIO
import ShioriCore
import UniformTypeIdentifiers

/// Generates crisp, copyrighted-free procedural manga/webtoon pages for Milestones 1 & 2 testing.
public actor LocalFixturePageSource: PageSource {
    private let manga: Manga
    private let chapter: Chapter
    private let outputDirectory: URL
    private let pageCount: Int
    private var cachedPages: [Page]?

    public init(
        manga: Manga,
        chapter: Chapter,
        outputDirectory: URL? = nil
    ) {
        self.manga = manga
        self.chapter = chapter
        self.outputDirectory = outputDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Shiori", directoryHint: .isDirectory)
            .appending(path: "Fixtures", directoryHint: .isDirectory)
            .appending(path: "Pages", directoryHint: .isDirectory)
        let count = chapter.totalPages ?? 12
        self.pageCount = min(max(count, 4), 24)
    }

    public func loadPages() async throws -> [Page] {
        if let cachedPages { return cachedPages }
        let chID = chapter.id ?? 0
        let pages = (0..<pageCount).map { index in
            Page(
                index: index,
                imageURL: "fixture://ch/\(chID)/p/\(index)",
                pageURL: nil,
                headers: [:]
            )
        }
        cachedPages = pages
        return pages
    }

    public func loadImageData(for page: Page) async throws -> Data {
        let chID = chapter.id ?? 0
        let fileURL = outputDirectory.appending(path: "ch_\(chID)_p_\(page.index).png")
        if let existing = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
           ImageMagicValidator.isValidImage(data: existing) {
            return existing
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let isWebtoon = manga.readingModeOverride == .webtoon || manga.readingModeOverride == .continuousVertical
        let isWideSpread = !isWebtoon && page.index == 3 && pageCount >= 6
        let width: Int
        let height: Int
        if isWebtoon {
            width = 900
            height = 2200
        } else if isWideSpread {
            width = 1800
            height = 1200
        } else {
            width = 1000
            height = 1480
        }

        let data = Self.renderPagePNG(
            width: width,
            height: height,
            mangaTitle: manga.title,
            chapterName: chapter.name,
            pageNumber: page.index + 1,
            totalPages: pageCount,
            isWebtoon: isWebtoon,
            isWideSpread: isWideSpread
        )
        try? data.write(to: fileURL, options: .atomic)
        return data
    }

    public func refreshPageList() async throws -> [Page] {
        cachedPages = nil
        return try await loadPages()
    }

    private static func renderPagePNG(
        width: Int,
        height: Int,
        mangaTitle: String,
        chapterName: String,
        pageNumber: Int,
        totalPages: Int,
        isWebtoon: Bool,
        isWideSpread: Bool
    ) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return Data()
        }

        let hue = Double((pageNumber * 37) % 360) / 360.0
        let bgValue: Double = isWebtoon ? 0.96 : 0.97
        ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [bgValue, bgValue, 0.95, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Subtle tinted panel frames mimicking manga gutters.
        let panelAccent = CGColor(
            colorSpace: colorSpace,
            components: [
                0.22 + 0.35 * sin(hue * 6.28) * 0.5 + 0.15,
                0.25 + 0.35 * cos(hue * 6.28) * 0.5 + 0.15,
                0.48,
                0.16
            ]
        )!
        let panelStroke = CGColor(colorSpace: colorSpace, components: [0.12, 0.12, 0.14, 0.85])!

        let margin: Double = isWebtoon ? 36 : 56
        let topH = Double(height) * 0.42
        let botH = Double(height) * 0.38
        let topRect = CGRect(x: margin, y: Double(height) - margin - topH, width: Double(width) - margin * 2, height: topH)
        let botRect = CGRect(x: margin, y: margin + 60, width: Double(width) - margin * 2, height: botH)

        ctx.setFillColor(panelAccent)
        ctx.fill(topRect)
        ctx.fill(botRect)

        ctx.setLineWidth(isWebtoon ? 3 : 5)
        ctx.setStrokeColor(panelStroke)
        ctx.stroke(topRect)
        ctx.stroke(botRect)

        if isWideSpread {
            ctx.setLineWidth(2)
            ctx.strokeLineSegments(between: [
                CGPoint(x: Double(width) / 2, y: 0),
                CGPoint(x: Double(width) / 2, y: Double(height))
            ])
        }

        // Draw crisp centered text metadata using CoreText.
        let heading = "\(pageNumber) / \(totalPages)"
        let subtitle = isWideSpread ? "\(chapterName) — Wide Spread" : chapterName
        drawText(heading, fontSize: isWebtoon ? 96 : 112, y: Double(height) * 0.62, width: Double(width), in: ctx, colorSpace: colorSpace)
        drawText(mangaTitle, fontSize: 40, y: Double(height) * 0.27, width: Double(width), in: ctx, colorSpace: colorSpace)
        drawText(subtitle, fontSize: 30, y: Double(height) * 0.20, width: Double(width), in: ctx, colorSpace: colorSpace)

        guard let image = ctx.makeImage() else { return Data() }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
            return Data()
        }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return mutableData as Data
    }

    private static func drawText(
        _ string: String,
        fontSize: Double,
        y: Double,
        width: Double,
        in ctx: CGContext,
        colorSpace: CGColorSpace
    ) {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, fontSize, nil)
        let color = CGColor(colorSpace: colorSpace, components: [0.10, 0.12, 0.18, 0.92])!
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let attrString = NSAttributedString(string: string, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attrString)
        let bounds = CTLineGetBoundsWithOptions(line, [])
        let x = max(24, (width - bounds.width) / 2.0)
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, ctx)
    }
}
