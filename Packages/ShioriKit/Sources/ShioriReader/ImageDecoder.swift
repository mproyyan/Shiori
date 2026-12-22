import CoreGraphics
import Foundation
import ImageIO

/// Off-main-thread `CGImageSource` inspector, thumbnail decoder, and width-preserving Webtoon strip slicer.
public enum ImageDecoder {
    public static let defaultMaxPixelSize = 3200
    public static let defaultWebtoonMaxWidthPixels = 2048
    public static let defaultWebtoonSliceHeightPixels = 2048

    public static func readPixelSize(from data: Data) -> CGSize? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Double,
              let height = props[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else {
            return nil
        }

        // Swap dimensions for rotated EXIF orientations (5–8).
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        if (5...8).contains(orientation) {
            return CGSize(width: height, height: width)
        }
        return CGSize(width: width, height: height)
    }

    public static func decodeThumbnail(from data: Data, maxPixelSize: Int = defaultMaxPixelSize) -> CGImage? {
        let cappedMax = min(max(maxPixelSize, 64), defaultMaxPixelSize)
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: cappedMax
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    /// Decodes a page preserving width up to `targetMaxWidthPixels` (never upscaling) and slices tall strips
    /// into standalone sRGB BGRA32 `CGImage` bands so each slice stays well under GPU texture limits.
    public static func decodeForWebtoon(
        from data: Data,
        targetMaxWidthPixels: Int = defaultWebtoonMaxWidthPixels,
        sliceHeightPixels: Int = defaultWebtoonSliceHeightPixels
    ) -> [CGImage] {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWidth = props[kCGImagePropertyPixelWidth] as? Double,
              let rawHeight = props[kCGImagePropertyPixelHeight] as? Double,
              rawWidth > 0, rawHeight > 0 else {
            return []
        }

        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let orientedSize = (5...8).contains(orientation)
            ? CGSize(width: rawHeight, height: rawWidth)
            : CGSize(width: rawWidth, height: rawHeight)

        let maxWidth = Double(max(64, targetMaxWidthPixels))
        let scale = min(1.0, maxWidth / max(1.0, orientedSize.width))

        let decoded: CGImage?
        if scale < 1.0 || orientation != 1 {
            let maxEdge = max(64, Int(ceil(max(orientedSize.width * scale, orientedSize.height * scale))))
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxEdge
            ]
            decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
        } else {
            let fullOptions: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: false]
            decoded = CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary)
        }

        guard let decoded else { return [] }

        let effectiveSliceHeight = max(sliceHeightPixels, 512)
        if decoded.height <= effectiveSliceHeight + (effectiveSliceHeight / 4) {
            let fullRect = CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height)
            guard let single = copySlice(from: decoded, rect: fullRect) else { return [decoded] }
            return [single]
        }

        var slices: [CGImage] = []
        slices.reserveCapacity((decoded.height + effectiveSliceHeight - 1) / effectiveSliceHeight)
        var y = 0
        while y < decoded.height {
            let bandHeight = min(effectiveSliceHeight, decoded.height - y)
            let rect = CGRect(x: 0, y: y, width: decoded.width, height: bandHeight)
            if let slice = copySlice(from: decoded, rect: rect) {
                slices.append(slice)
            }
            y += bandHeight
        }
        return slices
    }

    /// Copies `rect` out of `source` into an independent sRGB BGRA32 bitmap so the parent buffer can be released.
    private static func copySlice(from source: CGImage, rect: CGRect) -> CGImage? {
        guard let cropped = source.cropping(to: rect) else { return nil }
        let width = cropped.width
        let height = cropped.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return cropped
        }

        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? cropped
    }
}
