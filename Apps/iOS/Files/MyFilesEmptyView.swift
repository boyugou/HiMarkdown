import PlatformKit
import UIKit

/// Centered placeholder shown when a My Files folder has no documents yet —
/// a friendlier first impression than a blank grid.
final class MyFilesEmptyView: UICollectionReusableView {
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        icon.image = UIImage(systemName: "folder")
        icon.tintColor = .tertiaryLabel
        icon.contentMode = .scaleAspectFit
        icon.isAccessibilityElement = false
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 52, weight: .regular)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, subtitleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.medium
        stack.setCustomSpacing(Spacing.xLarge, after: icon)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        icon.isHidden = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: MyFilesEmptyView, _) in
            view.icon.isHidden = view.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        }
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            titleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subtitleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = super.preferredLayoutAttributesFitting(attributes)
        if let collection = superview as? UICollectionView {
            let insets = collection.adjustedContentInset
            let visibleHeight = collection.bounds.height - insets.top - insets.bottom
            fitted.size.height = max(fitted.size.height, visibleHeight)
        }
        return fitted
    }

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
