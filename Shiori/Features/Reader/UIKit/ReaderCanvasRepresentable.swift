import ShioriCore
import SwiftUI

/// SwiftUI wrapper switching cleanly between the UIKit Webtoon and Paged reader hosts.
struct ReaderCanvasRepresentable: UIViewControllerRepresentable {
    let viewModel: ReaderViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc: UIViewController
        if viewModel.isWebtoonMode {
            let webtoon = WebtoonCollectionViewController()
            webtoon.delegate = context.coordinator
            vc = webtoon
        } else {
            let paged = PagedReaderViewController()
            paged.delegate = context.coordinator
            vc = paged
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.viewModel = viewModel

        if let webtoon = uiViewController as? WebtoonCollectionViewController {
            let gap = viewModel.effectiveReadingMode == .webtoon ? 0 : viewModel.settings.webtoonGapPoints
            webtoon.configure(
                chapterToken: viewModel.chapterLoadToken,
                jumpToken: viewModel.jumpRequestToken,
                chapterID: viewModel.currentChapter?.id ?? 0,
                pages: viewModel.pages,
                currentPageIndex: viewModel.currentPageIndex,
                source: viewModel.currentPageSource,
                pipeline: viewModel.pageImagePipeline,
                gapPoints: gap,
                sidePaddingPercent: viewModel.settings.sidePaddingPercent,
                nextTransition: viewModel.nextTransition
            )
        } else if let paged = uiViewController as? PagedReaderViewController {
            paged.configure(
                chapterToken: viewModel.chapterLoadToken,
                jumpToken: viewModel.jumpRequestToken,
                chapterID: viewModel.currentChapter?.id ?? 0,
                pages: viewModel.pages,
                aspectRatios: viewModel.aspectRatios,
                currentPageIndex: viewModel.currentPageIndex,
                source: viewModel.currentPageSource,
                pipeline: viewModel.pageImagePipeline,
                readingMode: viewModel.effectiveReadingMode,
                scaleType: viewModel.settings.scaleType,
                sidePaddingPercent: viewModel.settings.sidePaddingPercent,
                animateTransitions: viewModel.settings.animatePageTransitions,
                dualPageLandscape: viewModel.settings.enableDualPageLandscape,
                shiftFirstPage: viewModel.settings.shiftFirstPageForSpread,
                nextTransition: viewModel.nextTransition,
                previousTransition: viewModel.previousTransition
            )
        }
    }

    @MainActor
    final class Coordinator: ReaderCanvasDelegate {
        var viewModel: ReaderViewModel

        init(viewModel: ReaderViewModel) {
            self.viewModel = viewModel
        }

        func canvasDidChangePage(to index: Int) {
            viewModel.pageDidChange(to: index)
        }

        func canvasDidUpdateScrollProgress(_ progress: Double) {
            viewModel.scrollProgressDidChange(progress)
        }

        func canvasDidLoadAspectRatio(_ ratio: Double, forPageIndex index: Int) {
            viewModel.recordAspectRatio(ratio, forPageIndex: index)
        }

        func canvasDidTap(normalizedX: Double, normalizedY: Double) {
            viewModel.handleTap(normalizedX: normalizedX, normalizedY: normalizedY)
        }

        func canvasDidRequestNextChapter() {
            Task { await viewModel.goToNextChapter() }
        }

        func canvasDidRequestPreviousChapter() {
            Task { await viewModel.goToPreviousChapter() }
        }
    }
}
