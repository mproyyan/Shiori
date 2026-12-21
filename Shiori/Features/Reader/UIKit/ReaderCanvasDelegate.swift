import Foundation

/// Delegate protocol forwarding UIKit reader canvas events back to `ReaderViewModel`.
@MainActor
protocol ReaderCanvasDelegate: AnyObject {
    func canvasDidChangePage(to index: Int)
    func canvasDidUpdateScrollProgress(_ progress: Double)
    func canvasDidLoadAspectRatio(_ ratio: Double, forPageIndex index: Int)
    func canvasDidTap(normalizedX: Double, normalizedY: Double)
    func canvasDidRequestNextChapter()
    func canvasDidRequestPreviousChapter()
}
