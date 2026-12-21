import ShioriCore
import ShioriReader
import UIKit

/// Native chapter boundary transition card displayed before page 0 or after the last page.
@MainActor
final class ChapterTransitionViewController: UIViewController {
    let info: ChapterTransitionInfo
    private let onActivate: () -> Void

    init(info: ChapterTransitionInfo, onActivate: @escaping () -> Void) {
        self.info = info
        self.onActivate = onActivate
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let heading = UILabel()
        heading.font = .preferredFont(forTextStyle: .headline)
        heading.textColor = .white
        heading.numberOfLines = 0
        heading.textAlignment = .center
        heading.text = info.direction == .next
            ? "Finished: \(info.currentChapter.name)"
            : "Start of: \(info.currentChapter.name)"
        stack.addArrangedSubview(heading)

        let detail = UILabel()
        detail.font = .preferredFont(forTextStyle: .body)
        detail.textColor = .lightGray
        detail.numberOfLines = 0
        detail.textAlignment = .center
        if let target = info.targetChapter {
            detail.text = info.direction == .next ? "Next: \(target.name)" : "Previous: \(target.name)"
        } else {
            detail.text = info.direction == .next ? "No next chapter — End of series." : "No previous chapter."
        }
        stack.addArrangedSubview(detail)

        if let warning = info.missingChapterWarning {
            let badge = UILabel()
            badge.font = .preferredFont(forTextStyle: .subheadline)
            badge.textColor = .systemOrange
            badge.text = "⚠ \(warning)"
            stack.addArrangedSubview(badge)
        }

        if info.targetChapter != nil {
            var config = UIButton.Configuration.filled()
            config.title = info.direction == .next ? "Open Next Chapter" : "Open Previous Chapter"
            let button = UIButton(configuration: config)
            button.addAction(UIAction { [weak self] _ in
                self?.onActivate()
            }, for: .touchUpInside)
            stack.addArrangedSubview(button)
        }

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])
    }
}
