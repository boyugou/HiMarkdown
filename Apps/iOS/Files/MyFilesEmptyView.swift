import UIKit

/// Centered placeholder shown when a My Files folder has no documents yet —
/// a friendlier first impression than a blank grid.
final class MyFilesEmptyView: UIView {
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        icon.image = UIImage(systemName: "folder")
        icon.tintColor = .tertiaryLabel
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 52, weight: .regular)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center

        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(16, after: icon)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(isRoot: Bool) {
        icon.image = UIImage(systemName: "folder")
        titleLabel.text = NSLocalizedString("No Documents Yet", comment: "")
        subtitleLabel.text = isRoot
            ? NSLocalizedString("Tap + to create your first Markdown document or a folder.", comment: "")
            : NSLocalizedString("This folder is empty. Tap + to add a document.", comment: "")
    }

    /// The placeholder shown when a search returns nothing, naming the query so
    /// the reader sees what was searched for.
    func configureNoResults(query: String) {
        icon.image = UIImage(systemName: "magnifyingglass")
        titleLabel.text = NSLocalizedString("No Results", comment: "")
        subtitleLabel.text = String(
            format: NSLocalizedString("No documents match \u{201C}%@\u{201D}.", comment: ""),
            query
        )
    }
}
