import ShioriCore
import ShioriReader
import UIKit

/// Self-contained cell rendering one vertical Webtoon / continuous strip page.
@MainActor
final class WebtoonPageCell: UICollectionViewCell {
    static let reuseID = "WebtoonPageCell"

    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retryButton = UIButton(type: .system)
    private var loadTask: Task<Void, Never>?
    private var currentRetryAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .clear

        imageView.contentMode = .scaleToFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .secondaryLabel
        contentView.addSubview(spinner)

        var config = UIButton.Configuration.bordered()
        config.title = "Retry Page"
        retryButton.configuration = config
        retryButton.isHidden = true
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.addAction(UIAction { [weak self] _ in
            self?.currentRetryAction?()
        }, for: .touchUpInside)
        contentView.addSubview(retryButton)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            retryButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        imageView.image = nil
        retryButton.isHidden = true
        spinner.stopAnimating()
    }

    func configure(
        chapterID: Int64,
        page: Page,
        sliceIndex: Int,
        cachedSliceImage: CGImage?,
        source: any PageSource,
        pipeline: PageImagePipeline,
        onSlicesLoaded: @escaping (_ slices: [CGImage], _ sliceRatios: [Double], _ overallRatio: Double) -> Void
    ) {
        currentRetryAction = { [weak self] in
            self?.configure(
                chapterID: chapterID,
                page: page,
                sliceIndex: sliceIndex,
                cachedSliceImage: nil,
                source: source,
                pipeline: pipeline,
                onSlicesLoaded: onSlicesLoaded
            )
        }

        loadTask?.cancel()
        loadTask = nil
        retryButton.isHidden = true

        if let cachedSliceImage {
            spinner.stopAnimating()
            imageView.image = UIImage(cgImage: cachedSliceImage)
            return
        }

        spinner.startAnimating()

        loadTask = Task { [weak self] in
            do {
                let slices = try await pipeline.loadWebtoonSlices(
                    chapterID: chapterID,
                    page: page,
                    source: source
                )
                guard !Task.isCancelled, let self, !slices.isEmpty else { return }
                self.spinner.stopAnimating()
                let clampedSliceIndex = min(max(sliceIndex, 0), slices.count - 1)
                self.imageView.image = UIImage(cgImage: slices[clampedSliceIndex])

                let sliceRatios = slices.map { slice -> Double in
                    slice.height > 0 ? Double(slice.width) / Double(slice.height) : 0.7
                }
                let totalHeight = slices.reduce(0) { $0 + $1.height }
                let overallWidth = slices.first?.width ?? 0
                let overallRatio = totalHeight > 0 ? Double(overallWidth) / Double(totalHeight) : 0.7
                onSlicesLoaded(slices, sliceRatios, overallRatio)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.spinner.stopAnimating()
                self.retryButton.isHidden = false
            }
        }
    }
}
