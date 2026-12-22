import CoreGraphics
import Foundation

/// Wrapper storing sliced Webtoon `CGImage` bands, total pixel byte cost, and overall aspect ratio in `NSCache`.
final class DecodedWebtoonSlicesBox: NSObject, @unchecked Sendable {
    let slices: [CGImage]
    let byteCost: Int
    let overallAspectRatio: Double

    init(slices: [CGImage]) {
        self.slices = slices
        let totalBytes = slices.reduce(0) { $0 + ($1.bytesPerRow * $1.height) }
        self.byteCost = max(totalBytes, 1)

        let totalHeight = slices.reduce(0) { $0 + $1.height }
        let width = slices.first?.width ?? 0
        self.overallAspectRatio = totalHeight > 0 ? Double(width) / Double(totalHeight) : 0.7
    }
}
