import ShioriCore
import ShioriReader
import UIKit

/// Trailing footer cell rendering the next-chapter transition card at the end of a Webtoon chapter.
@MainActor
final class WebtoonTransitionFooterView: UICollectionReusableView {
    static let reuseID = "WebtoonTransitionFooterView"

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let warningLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private var onTapNext: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)

        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .lightGray
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0
        stack.addArrangedSubview(detailLabel)

        warningLabel.font = .preferredFont(forTextStyle: .subheadline)
        warningLabel.textColor = .systemOrange
        warningLabel.isHidden = true
        stack.addArrangedSubview(warningLabel)

        var config = UIButton.Configuration.filled()
        config.title = "Open Next Chapter"
        actionButton.configuration = config
        actionButton.addAction(UIAction { [weak self] _ in
            self?.onTapNext?()
        }, for: .touchUpInside)
        stack.addArrangedSubview(actionButton)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(info: ChapterTransitionInfo?, onNext: @escaping () -> Void) {
        self.onTapNext = onNext
        guard let info else {
            titleLabel.text = "End of Chapter"
            detailLabel.text = ""
            warningLabel.isHidden = true
            actionButton.isHidden = true
            return
        }
        titleLabel.text = "Finished: \(info.currentChapter.name)"
        if let target = info.targetChapter {
            detailLabel.text = "Next: \(target.name)"
            actionButton.isHidden = false
        } else {
            detailLabel.text = "No next chapter — End of series."
            actionButton.isHidden = true
        }
        if let warning = info.missingChapterWarning {
            warningLabel.text = "⚠ \(warning)"
            warningLabel.isHidden = false
        } else {
            warningLabel.isHidden = true
        }
    }
}
