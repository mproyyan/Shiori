import CoreGraphics
import Foundation
import ImageIO

/// Off-main-thread `CGImageSource` inspector and eager thumbnail decoder.
public enum ImageDecoder {
    public static let defaultMaxPixelSize = 3200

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
}
