import ShioriCore
import ShioriReader
import UIKit

/// Continuous vertical Webtoon / strip reader backed by `UICollectionView` with seamless vertical slicing.
/// Each logical page maps to one section (`section == pageIndex`), and its vertical image bands map to items.
@MainActor
final class WebtoonCollectionViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
    weak var delegate: (any ReaderCanvasDelegate)?

    private let layout = UICollectionViewFlowLayout()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)

    private var chapterID: Int64 = 0
    private var pages: [Page] = []
    private var sliceAspectRatios: [Int: [Double]] = [:]
    private var recentlyLoadedSlices: [Int: [CGImage]] = [:]
    private var recentSliceOrder: [Int] = []
    private let maxRecentSlicePages = 4

    private var source: (any PageSource)?
    private var pipeline: PageImagePipeline?
    private var nextTransition: ChapterTransitionInfo?
    private var gapPoints: Double = 0
    private var sidePaddingPercent: Double = 0
    private var loadedChapterToken: Int = -1
    private var handledJumpToken: Int = -1
    private var currentZoomScale: CGFloat = 1.0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        layout.scrollDirection = .vertical
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0

        collectionView.backgroundColor = .clear
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.register(WebtoonPageCell.self, forCellWithReuseIdentifier: WebtoonPageCell.reuseID)
        collectionView.register(
            WebtoonTransitionFooterView.self,
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionFooter,
            withReuseIdentifier: WebtoonTransitionFooterView.reuseID
        )
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.delegate = self
        collectionView.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        collectionView.addGestureRecognizer(pinch)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        recentlyLoadedSlices.removeAll()
        recentSliceOrder.removeAll()
    }

    func configure(
        chapterToken: Int,
        jumpToken: Int,
        chapterID: Int64,
        pages: [Page],
        currentPageIndex: Int,
        source: (any PageSource)?,
        pipeline: PageImagePipeline,
        gapPoints: Double,
        sidePaddingPercent: Double,
        nextTransition: ChapterTransitionInfo?
    ) {
        let spacingChanged = self.gapPoints != gapPoints || self.sidePaddingPercent != sidePaddingPercent
        self.chapterID = chapterID
        self.pages = pages
        self.source = source
        self.pipeline = pipeline
        self.gapPoints = gapPoints
        self.sidePaddingPercent = sidePaddingPercent
        self.nextTransition = nextTransition
        // Slices within the same page always stitch seamlessly with 0 spacing.
        layout.minimumLineSpacing = 0

        let isNewChapter = loadedChapterToken != chapterToken
        let isJump = handledJumpToken != jumpToken

        if isNewChapter {
            loadedChapterToken = chapterToken
            handledJumpToken = jumpToken
            sliceAspectRatios = [:]
            recentlyLoadedSlices.removeAll()
            recentSliceOrder.removeAll()
            collectionView.reloadData()
            collectionView.layoutIfNeeded()
            scrollToPage(currentPageIndex, animated: false)
        } else if spacingChanged {
            layout.invalidateLayout()
        } else if isJump {
            handledJumpToken = jumpToken
            scrollToPage(currentPageIndex, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    // MARK: - DataSource & FlowLayout

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        pages.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        max(1, sliceAspectRatios[section]?.count ?? 1)
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: WebtoonPageCell.reuseID, for: indexPath) as? WebtoonPageCell,
              let source, let pipeline else {
            return UICollectionViewCell()
        }
        let pageIndex = indexPath.section
        let sliceIndex = indexPath.item
        let page = pages[pageIndex]
        let cachedSlice: CGImage?
        if let slices = recentlyLoadedSlices[pageIndex], sliceIndex < slices.count {
            cachedSlice = slices[sliceIndex]
        } else {
            cachedSlice = nil
        }

        cell.configure(
            chapterID: chapterID,
            page: page,
            sliceIndex: sliceIndex,
            cachedSliceImage: cachedSlice,
            source: source,
            pipeline: pipeline
        ) { [weak self] slices, sliceRatios, overallRatio in
            guard let self else { return }
            self.updateSlices(slices, ratios: sliceRatios, overallRatio: overallRatio, for: pageIndex)
        }
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView,
        viewForSupplementaryElementOfKind kind: String,
        at indexPath: IndexPath
    ) -> UICollectionReusableView {
        guard kind == UICollectionView.elementKindSectionFooter,
              let footer = collectionView.dequeueReusableSupplementaryView(
                ofKind: kind,
                withReuseIdentifier: WebtoonTransitionFooterView.reuseID,
                for: indexPath
              ) as? WebtoonTransitionFooterView else {
            return UICollectionReusableView()
        }
        if indexPath.section == pages.count - 1 {
            footer.configure(info: nextTransition) { [weak self] in
                self?.delegate?.canvasDidRequestNextChapter()
            }
        }
        return footer
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let width = contentWidth(in: collectionView)
        let ratio = sliceAspectRatios[indexPath.section]?[safe: indexPath.item] ?? (1.0 / 1.45)
        let height = max(1, (width / max(ratio, 0.001)).rounded(.toNearestOrAwayFromZero))
        return CGSize(width: width, height: height)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        insetForSectionAt section: Int
    ) -> UIEdgeInsets {
        let padding = horizontalPaddingPoints(in: collectionView)
        let bottomGap = (section < pages.count - 1) ? gapPoints : 0
        return UIEdgeInsets(top: 0, left: padding, bottom: bottomGap, right: padding)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        referenceSizeForFooterInSection section: Int
    ) -> CGSize {
        guard !pages.isEmpty, section == pages.count - 1 else { return .zero }
        return CGSize(width: collectionView.bounds.width, height: 220)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !pages.isEmpty else { return }
        let maxOffset = max(1, scrollView.contentSize.height - scrollView.bounds.height)
        let progress = Double((scrollView.contentOffset.y + scrollView.contentInset.top) / maxOffset)
        delegate?.canvasDidUpdateScrollProgress(min(max(progress, 0), 1))

        let centerPoint = CGPoint(x: scrollView.bounds.midX, y: scrollView.contentOffset.y + scrollView.bounds.height * 0.4)
        if let indexPath = collectionView.indexPathForItem(at: centerPoint) {
            delegate?.canvasDidChangePage(to: indexPath.section)
        }
    }

    // MARK: - Gestures & Helpers

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        let point = gesture.location(in: view)
        delegate?.canvasDidTap(
            normalizedX: Double(point.x / view.bounds.width),
            normalizedY: Double(point.y / view.bounds.height)
        )
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .changed:
            let nextScale = min(max(currentZoomScale * gesture.scale, 1.0), 2.8)
            collectionView.transform = CGAffineTransform(scaleX: nextScale, y: nextScale)
            gesture.scale = 1.0
            currentZoomScale = nextScale
        case .ended, .cancelled:
            if currentZoomScale < 1.05 {
                currentZoomScale = 1.0
                UIView.animate(withDuration: 0.2) {
                    self.collectionView.transform = .identity
                }
            }
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }

    private func horizontalPaddingPoints(in collectionView: UICollectionView) -> CGFloat {
        let paddingFraction = max(0, min(sidePaddingPercent, 20)) / 100.0
        return (collectionView.bounds.width * paddingFraction).rounded(.toNearestOrAwayFromZero)
    }

    private func contentWidth(in collectionView: UICollectionView) -> CGFloat {
        let padding = horizontalPaddingPoints(in: collectionView)
        return max(1, (collectionView.bounds.width - padding * 2.0).rounded(.down))
    }

    private func cacheRecentSlices(_ slices: [CGImage], for pageIndex: Int) {
        recentlyLoadedSlices[pageIndex] = slices
        recentSliceOrder.removeAll { $0 == pageIndex }
        recentSliceOrder.append(pageIndex)
        while recentSliceOrder.count > maxRecentSlicePages {
            let evicted = recentSliceOrder.removeFirst()
            recentlyLoadedSlices.removeValue(forKey: evicted)
        }
    }

    private func sectionHeight(for ratios: [Double], width: CGFloat) -> CGFloat {
        ratios.reduce(0) { sum, ratio in
            sum + max(1, (width / max(ratio, 0.001)).rounded(.toNearestOrAwayFromZero))
        }
    }

    private func updateSlices(_ slices: [CGImage], ratios: [Double], overallRatio: Double, for pageIndex: Int) {
        guard pageIndex >= 0, pageIndex < pages.count, !ratios.isEmpty else { return }
        cacheRecentSlices(slices, for: pageIndex)

        if let existing = sliceAspectRatios[pageIndex],
           existing.count == ratios.count,
           zip(existing, ratios).allSatisfy({ abs($0 - $1) <= 0.005 }) {
            return
        }

        let width = contentWidth(in: collectionView)
        let oldRatios = sliceAspectRatios[pageIndex] ?? [1.0 / 1.45]
        let oldHeight = sectionHeight(for: oldRatios, width: width)
        let newHeight = sectionHeight(for: ratios, width: width)
        let heightDelta = newHeight - oldHeight

        let isAboveViewport: Bool
        if let firstAttrs = layout.layoutAttributesForItem(at: IndexPath(item: 0, section: pageIndex)) {
            let sectionMaxY = firstAttrs.frame.minY + oldHeight
            isAboveViewport = sectionMaxY <= collectionView.contentOffset.y + 1
        } else {
            isAboveViewport = false
        }

        sliceAspectRatios[pageIndex] = ratios
        delegate?.canvasDidLoadAspectRatio(overallRatio, forPageIndex: pageIndex)

        UIView.performWithoutAnimation {
            collectionView.reloadSections(IndexSet(integer: pageIndex))
            collectionView.layoutIfNeeded()
            if isAboveViewport && abs(heightDelta) > 0.5 {
                let targetY = max(-collectionView.contentInset.top, collectionView.contentOffset.y + heightDelta)
                collectionView.contentOffset.y = targetY
            }
        }
    }

    private func scrollToPage(_ index: Int, animated: Bool) {
        guard index >= 0,
              index < pages.count,
              collectionView.numberOfSections > index,
              collectionView.numberOfItems(inSection: index) > 0 else {
            return
        }
        collectionView.scrollToItem(at: IndexPath(item: 0, section: index), at: .top, animated: animated)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
