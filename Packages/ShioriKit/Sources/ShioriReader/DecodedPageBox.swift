import CoreGraphics
import Foundation

/// Wrapper storing a decoded `CGImage`, its pixel aspect ratio, and estimated byte cost inside `NSCache`.
final class DecodedPageBox: NSObject, @unchecked Sendable {
    let image: CGImage
    let byteCost: Int
    let aspectRatio: Double

    init(image: CGImage) {
        self.image = image
        self.byteCost = max(image.bytesPerRow * image.height, 1)
        self.aspectRatio = image.height > 0 ? Double(image.width) / Double(image.height) : 0.7
    }
}
