import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generates clean procedural PNG cover images without requiring UIKit or copyrighted assets.
public enum ProceduralImageGenerator {
    public static func writeCoverPNG(
        to url: URL,
        primaryRGB: (Double, Double, Double),
        accentRGB: (Double, Double, Double),
        width: Int = 360,
        height: Int = 540
    ) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return
        }

        let colors = [
            CGColor(colorSpace: colorSpace, components: [primaryRGB.0, primaryRGB.1, primaryRGB.2, 1.0]),
            CGColor(colorSpace: colorSpace, components: [accentRGB.0, accentRGB.1, accentRGB.2, 1.0])
        ].compactMap { $0 } as CFArray

        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(height)),
                end: CGPoint(x: CGFloat(width), y: 0),
                options: []
            )
        }

        // Subtle geometric diagonal accent bars to make covers visually distinct.
        context.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.14])!)
        context.fill(CGRect(x: 24, y: 42, width: width - 48, height: 10))
        context.fill(CGRect(x: 24, y: 66, width: width / 2, height: 8))
        context.fillEllipse(in: CGRect(x: width - 150, y: height - 180, width: 112, height: 112))

        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
              ) else {
            return
        }

        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}
