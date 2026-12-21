import ShioriCore
import ShioriReader
import UIKit

/// Displays a single page or paired landscape spread inside a zoomable `UIScrollView`.
@MainActor
final class ZoomablePageViewController: UIViewController, UIScrollViewDelegate {
    let spreadItem: ReaderSpreadItem
    private let chapterID: Int64
    private let pages: [Page]
    private let source: any PageSource
    private let pipeline: PageImagePipeline
    private let scaleType: ScaleType
    private let sidePaddingPercent: Double
    private let onAspectRatio: (Double, Int) -> Void

    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retryButton = UIButton(type: .system)
    private var loadTask: Task<Void, Never>?

    init(
        spreadItem: ReaderSpreadItem,
        chapterID: Int64,
        pages: [Page],
        source: any PageSource,
        pipeline: PageImagePipeline,
        scaleType: ScaleType,
        sidePaddingPercent: Double,
        onAspectRatio: @escaping (Double, Int) -> Void
    ) {
        self.spreadItem = spreadItem
        self.chapterID = chapterID
        self.pages = pages
        self.source = source
        self.pipeline = pipeline
        self.scaleType = scaleType
        self.sidePaddingPercent = sidePaddingPercent
        self.onAspectRatio = onAspectRatio
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    var isZoomedIn: Bool {
        scrollView.zoomScale > 1.01
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        scrollView.delegate = self
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 3.5
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.alignment = .fill
        stackView.spacing = 2
        stackView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stackView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .secondaryLabel
        view.addSubview(spinner)

        var config = UIButton.Configuration.bordered()
        config.title = "Retry Page"
        config.image = UIImage(systemName: "arrow.clockwise")
        retryButton.configuration = config
        retryButton.isHidden = true
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.addAction(UIAction { [weak self] _ in
            self?.loadImages()
        }, for: .touchUpInside)
        view.addSubview(retryButton)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stackView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            stackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        loadImages()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        loadTask?.cancel()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        stackView
    }

    func resetZoom() {
        scrollView.setZoomScale(1.0, animated: false)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if scrollView.zoomScale > 1.01 {
            scrollView.setZoomScale(1.0, animated: true)
        } else {
            let point = gesture.location(in: stackView)
            let zoomRect = CGRect(
                x: point.x - stackView.bounds.width / 4.4,
                y: point.y - stackView.bounds.height / 4.4,
                width: stackView.bounds.width / 2.2,
                height: stackView.bounds.height / 2.2
            )
            scrollView.zoom(to: zoomRect, animated: true)
        }
    }

    private func loadImages() {
        loadTask?.cancel()
        retryButton.isHidden = true
        spinner.startAnimating()

        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let padding = max(0, min(sidePaddingPercent, 20))
        stackView.layoutMargins = UIEdgeInsets(top: 0, left: padding, bottom: 0, right: padding)
        stackView.isLayoutMarginsRelativeArrangement = padding > 0

        let contentMode: UIView.ContentMode = switch scaleType {
        case .fitScreen, .smartFit, .fitWidth, .fitHeight: .scaleAspectFit
        case .original: .center
        }

        let imageViews = spreadItem.pageIndices.map { _ -> UIImageView in
            let iv = UIImageView()
            iv.contentMode = contentMode
            iv.clipsToBounds = true
            stackView.addArrangedSubview(iv)
            return iv
        }

        let indices = spreadItem.pageIndices
        let chID = chapterID
        let pagesSnapshot = pages
        let sourceSnapshot = source
        let pipelineSnapshot = pipeline

        loadTask = Task { [weak self] in
            var anyFailed = false
            for (slot, pageIndex) in indices.enumerated() {
                guard pageIndex >= 0, pageIndex < pagesSnapshot.count else { continue }
                let page = pagesSnapshot[pageIndex]
                do {
                    let cgImage = try await pipelineSnapshot.loadImage(
                        chapterID: chID,
                        page: page,
                        source: sourceSnapshot
                    )
                    guard !Task.isCancelled, let self else { return }
                    imageViews[slot].image = UIImage(cgImage: cgImage)
                    if cgImage.height > 0 {
                        self.onAspectRatio(Double(cgImage.width) / Double(cgImage.height), pageIndex)
                    }
                } catch {
                    anyFailed = true
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.spinner.stopAnimating()
            self.retryButton.isHidden = !anyFailed
        }
    }
}
