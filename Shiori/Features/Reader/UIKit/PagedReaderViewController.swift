import ShioriCore
import ShioriReader
import UIKit

/// Horizontal (LTR / RTL) and vertical paginated reader host powered by `UIPageViewController`.
@MainActor
final class PagedReaderViewController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    weak var delegate: (any ReaderCanvasDelegate)?

    private var pageController: UIPageViewController?
    private var readingMode: ReadingMode = .rightToLeft
    private var scaleType: ScaleType = .fitScreen
    private var sidePaddingPercent: Double = 0
    private var animateTransitions: Bool = true
    private var dualPageLandscape: Bool = true
    private var shiftFirstPage: Bool = true

    private var chapterID: Int64 = 0
    private var pages: [Page] = []
    private var aspectRatios: [Int: Double] = [:]
    private var source: (any PageSource)?
    private var pipeline: PageImagePipeline?
    private var nextTransition: ChapterTransitionInfo?
    private var previousTransition: ChapterTransitionInfo?
    private var spreads: [ReaderSpreadItem] = []
    private var currentSpreadIndex: Int = 0
    private var loadedChapterToken: Int = -1
    private var handledJumpToken: Int = -1

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.rebuildSpreadsAndDisplay(currentPageIndex: self?.currentPrimaryPageIndex() ?? 0, animated: false)
        }
    }

    func configure(
        chapterToken: Int,
        jumpToken: Int,
        chapterID: Int64,
        pages: [Page],
        aspectRatios: [Int: Double],
        currentPageIndex: Int,
        source: (any PageSource)?,
        pipeline: PageImagePipeline,
        readingMode: ReadingMode,
        scaleType: ScaleType,
        sidePaddingPercent: Double,
        animateTransitions: Bool,
        dualPageLandscape: Bool,
        shiftFirstPage: Bool,
        nextTransition: ChapterTransitionInfo?,
        previousTransition: ChapterTransitionInfo?
    ) {
        let orientationChanged = (readingMode == .vertical) != (self.readingMode == .vertical)
        let settingsChanged = orientationChanged
            || self.readingMode != readingMode
            || self.scaleType != scaleType
            || self.sidePaddingPercent != sidePaddingPercent
            || self.dualPageLandscape != dualPageLandscape
            || self.shiftFirstPage != shiftFirstPage

        self.readingMode = readingMode
        self.scaleType = scaleType
        self.sidePaddingPercent = sidePaddingPercent
        self.animateTransitions = animateTransitions
        self.dualPageLandscape = dualPageLandscape
        self.shiftFirstPage = shiftFirstPage
        self.chapterID = chapterID
        self.pages = pages
        self.aspectRatios = aspectRatios
        self.source = source
        self.pipeline = pipeline
        self.nextTransition = nextTransition
        self.previousTransition = previousTransition

        let isNewChapter = loadedChapterToken != chapterToken
        let isJump = handledJumpToken != jumpToken

        if pageController == nil || orientationChanged {
            installPageController()
        }

        if isNewChapter || settingsChanged {
            loadedChapterToken = chapterToken
            handledJumpToken = jumpToken
            rebuildSpreadsAndDisplay(currentPageIndex: currentPageIndex, animated: false)
        } else if isJump {
            handledJumpToken = jumpToken
            if let idx = SpreadBuilder.spreadIndex(containing: currentPageIndex, in: spreads) {
                let direction: UIPageViewController.NavigationDirection = idx >= currentSpreadIndex ? .forward : .reverse
                let shouldAnimate = animateTransitions && !UIAccessibility.isReduceMotionEnabled
                currentSpreadIndex = idx
                if let vc = makeSpreadVC(at: idx) {
                    pageController?.setViewControllers([vc], direction: direction, animated: shouldAnimate)
                }
            }
        }
    }

    // MARK: - UIPageViewControllerDataSource

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        if readingMode == .rightToLeft {
            return nextViewController(after: viewController)
        }
        return previousViewController(before: viewController)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        if readingMode == .rightToLeft {
            return previousViewController(before: viewController)
        }
        return nextViewController(after: viewController)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed, let visible = pageViewController.viewControllers?.first else { return }

        if let transitionVC = visible as? ChapterTransitionViewController {
            if transitionVC.info.direction == .next && transitionVC.info.targetChapter != nil {
                delegate?.canvasDidRequestNextChapter()
            } else if transitionVC.info.direction == .previous && transitionVC.info.targetChapter != nil {
                delegate?.canvasDidRequestPreviousChapter()
            }
            return
        }

        if let pageVC = visible as? ZoomablePageViewController,
           let idx = spreads.firstIndex(of: pageVC.spreadItem) {
            currentSpreadIndex = idx
            let reported = pageVC.spreadItem.pageIndices.last ?? pageVC.spreadItem.primaryPageIndex
            delegate?.canvasDidChangePage(to: reported)
        }
    }

    // MARK: - Tap Zones

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        let point = gesture.location(in: view)
        let normX = Double(point.x / view.bounds.width)
        let normY = Double(point.y / view.bounds.height)
        delegate?.canvasDidTap(normalizedX: normX, normalizedY: normY)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if let otherTap = otherGestureRecognizer as? UITapGestureRecognizer, otherTap.numberOfTapsRequired == 2 {
            return true
        }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }

    // MARK: - Helpers

    private func installPageController() {
        pageController?.willMove(toParent: nil)
        pageController?.view.removeFromSuperview()
        pageController?.removeFromParent()

        let orientation: UIPageViewController.NavigationOrientation = readingMode == .vertical ? .vertical : .horizontal
        let controller = UIPageViewController(transitionStyle: .scroll, navigationOrientation: orientation)
        controller.dataSource = self
        controller.delegate = self
        controller.view.backgroundColor = .clear
        controller.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(controller)
        view.insertSubview(controller.view, at: 0)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        controller.didMove(toParent: self)
        self.pageController = controller
    }

    private func rebuildSpreadsAndDisplay(currentPageIndex: Int, animated: Bool) {
        let isLandscape = view.bounds.width > view.bounds.height && view.bounds.width > 0
        let enableDual = dualPageLandscape && isLandscape && readingMode != .vertical
        spreads = SpreadBuilder.buildSpreads(
            pageCount: pages.count,
            aspectRatios: aspectRatios,
            dualPageEnabled: enableDual,
            shiftFirstPage: shiftFirstPage
        )

        guard !spreads.isEmpty else { return }
        let idx = SpreadBuilder.spreadIndex(containing: currentPageIndex, in: spreads) ?? 0
        currentSpreadIndex = idx
        if let vc = makeSpreadVC(at: idx) {
            pageController?.setViewControllers([vc], direction: .forward, animated: animated)
        }
    }

    private func previousViewController(before viewController: UIViewController) -> UIViewController? {
        if let transitionVC = viewController as? ChapterTransitionViewController {
            guard transitionVC.info.direction == .next, !spreads.isEmpty else { return nil }
            return makeSpreadVC(at: spreads.count - 1)
        }
        guard let pageVC = viewController as? ZoomablePageViewController,
              let idx = spreads.firstIndex(of: pageVC.spreadItem) else {
            return nil
        }
        if idx > 0 {
            return makeSpreadVC(at: idx - 1)
        }
        guard let prev = previousTransition else { return nil }
        return ChapterTransitionViewController(info: prev) { [weak self] in
            self?.delegate?.canvasDidRequestPreviousChapter()
        }
    }

    private func nextViewController(after viewController: UIViewController) -> UIViewController? {
        if let transitionVC = viewController as? ChapterTransitionViewController {
            guard transitionVC.info.direction == .previous, !spreads.isEmpty else { return nil }
            return makeSpreadVC(at: 0)
        }
        guard let pageVC = viewController as? ZoomablePageViewController,
              let idx = spreads.firstIndex(of: pageVC.spreadItem) else {
            return nil
        }
        if idx + 1 < spreads.count {
            return makeSpreadVC(at: idx + 1)
        }
        guard let next = nextTransition else { return nil }
        return ChapterTransitionViewController(info: next) { [weak self] in
            self?.delegate?.canvasDidRequestNextChapter()
        }
    }

    private func makeSpreadVC(at index: Int) -> ZoomablePageViewController? {
        guard index >= 0, index < spreads.count,
              let source, let pipeline else {
            return nil
        }
        return ZoomablePageViewController(
            spreadItem: spreads[index],
            chapterID: chapterID,
            pages: pages,
            source: source,
            pipeline: pipeline,
            scaleType: scaleType,
            sidePaddingPercent: sidePaddingPercent,
            onAspectRatio: { [weak self] ratio, pageIndex in
                self?.delegate?.canvasDidLoadAspectRatio(ratio, forPageIndex: pageIndex)
            }
        )
    }

    private func currentPrimaryPageIndex() -> Int {
        guard currentSpreadIndex >= 0, currentSpreadIndex < spreads.count else { return 0 }
        return spreads[currentSpreadIndex].primaryPageIndex
    }
}
