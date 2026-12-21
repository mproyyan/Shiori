import ShioriCore
import ShioriReader
import UIKit

/// Continuous vertical Webtoon / strip reader backed by `UICollectionView` with dynamic heights and pinch-zoom.
@MainActor
final class WebtoonCollectionViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
    weak var delegate: (any ReaderCanvasDelegate)?

    private let layout = UICollectionViewFlowLayout()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)

    private var chapterID: Int64 = 0
    private var pages: [Page] = []
    private var aspectRatios: [Int: Double] = [:]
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
        layout.minimumLineSpacing = gapPoints

        let isNewChapter = loadedChapterToken != chapterToken
        let isJump = handledJumpToken != jumpToken

        if isNewChapter {
            loadedChapterToken = chapterToken
            handledJumpToken = jumpToken
            aspectRatios = [:]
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

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        pages.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: WebtoonPageCell.reuseID, for: indexPath) as? WebtoonPageCell,
              let source, let pipeline else {
            return UICollectionViewCell()
        }
        let pageIndex = indexPath.item
        let page = pages[pageIndex]
        cell.configure(chapterID: chapterID, page: page, source: source, pipeline: pipeline) { [weak self] ratio in
            guard let self else { return }
            self.updateAspectRatio(ratio, for: pageIndex)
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
        footer.configure(info: nextTransition) { [weak self] in
            self?.delegate?.canvasDidRequestNextChapter()
        }
        return footer
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let paddingFraction = max(0, min(sidePaddingPercent, 20)) / 100.0
        let width = max(1, collectionView.bounds.width * (1.0 - paddingFraction * 2.0))
        let ratio = aspectRatios[indexPath.item] ?? (1.0 / 1.45)
        let height = max(120, width / max(ratio, 0.05))
        return CGSize(width: width, height: height)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        referenceSizeForFooterInSection section: Int
    ) -> CGSize {
        CGSize(width: collectionView.bounds.width, height: pages.isEmpty ? 0 : 220)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !pages.isEmpty else { return }
        let maxOffset = max(1, scrollView.contentSize.height - scrollView.bounds.height)
        let progress = Double((scrollView.contentOffset.y + scrollView.contentInset.top) / maxOffset)
        delegate?.canvasDidUpdateScrollProgress(min(max(progress, 0), 1))

        let centerPoint = CGPoint(x: scrollView.bounds.midX, y: scrollView.contentOffset.y + scrollView.bounds.height * 0.4)
        if let indexPath = collectionView.indexPathForItem(at: centerPoint) {
            delegate?.canvasDidChangePage(to: indexPath.item)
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

    private func updateAspectRatio(_ ratio: Double, for pageIndex: Int) {
        guard ratio > 0 else { return }
        let previous = aspectRatios[pageIndex] ?? 0
        guard abs(previous - ratio) > 0.01 else { return }
        aspectRatios[pageIndex] = ratio
        delegate?.canvasDidLoadAspectRatio(ratio, forPageIndex: pageIndex)

        UIView.performWithoutAnimation {
            let context = UICollectionViewFlowLayoutInvalidationContext()
            context.invalidateItems(at: [IndexPath(item: pageIndex, section: 0)])
            layout.invalidateLayout(with: context)
            collectionView.layoutIfNeeded()
        }
    }

    private func scrollToPage(_ index: Int, animated: Bool) {
        guard index >= 0, index < pages.count else { return }
        collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .top, animated: animated)
    }
}
