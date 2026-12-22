import PlatformKit
import UIKit

/// The calm empty state shown in the split view's secondary (editor) column when
/// no document is open — a centered glyph and a short prompt, so the detail side
/// reads as deliberately empty rather than broken. Replaced by the editor as
/// soon as a document is chosen.
final class EditorPlaceholderViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let icon = UIImageView(image: UIImage(systemName: "doc.text"))
        icon.tintColor = .tertiaryLabel
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 56, weight: .regular)

        let titleLabel = UILabel()
        titleLabel.font = .preferredFont(forTextStyle: .title3)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .secondaryLabel
        titleLabel.textAlignment = .center
        titleLabel.text = NSLocalizedString("No Document Open", comment: "")

        let subtitleLabel = UILabel()
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .tertiaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0
        subtitleLabel.text = NSLocalizedString("Choose a document from My Files to start editing.", comment: "")

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.medium
        stack.setCustomSpacing(Spacing.xLarge, after: icon)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        // The file list covers part of this view on iPad.
        let visible = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: visible.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: visible.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: visible.trailingAnchor, constant: -40)
        ])
    }
}
