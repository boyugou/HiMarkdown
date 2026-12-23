import PlatformKit
import UIKit

/// Shown in place of the list when a folder has no documents yet, with a button that
/// starts one, and when a search finds nothing.
final class MyFilesEmptyView: UICollectionReusableView {
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let button = UIButton(configuration: .borderedProminent())
    private var create: (() -> Void)?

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

        button.configuration?.title = NSLocalizedString("New Document", comment: "")
        button.configuration?.image = UIImage(systemName: "square.and.pencil")
        button.configuration?.imagePadding = Spacing.small
        button.configuration?.buttonSize = .large
        button.configuration?.cornerStyle = .capsule
        button.addAction(UIAction { [weak self] _ in self?.create?() }, for: .primaryActionTriggered)

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, subtitleLabel, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.medium
        stack.setCustomSpacing(Spacing.xLarge, after: icon)
        stack.setCustomSpacing(Spacing.xLarge, after: subtitleLabel)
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

    func configure(isRoot: Bool, create: @escaping () -> Void) {
        self.create = create
        button.isHidden = false
        icon.image = UIImage(systemName: "folder")
        titleLabel.text = NSLocalizedString("No Documents Yet", comment: "")
        subtitleLabel.text = isRoot
            ? NSLocalizedString(
                "Notes you write appear here. The menu above opens files from iCloud Drive.",
                comment: ""
            )
            : NSLocalizedString("This folder is empty.", comment: "")
    }

    /// The placeholder shown when a search returns nothing, naming the query so
    /// the reader sees what was searched for.
    func configureNoResults(query: String) {
        button.isHidden = true
        icon.image = UIImage(systemName: "magnifyingglass")
        titleLabel.text = NSLocalizedString("No Results", comment: "")
        subtitleLabel.text = String(
            format: NSLocalizedString("No documents match \u{201C}%@\u{201D}.", comment: ""),
            query
        )
    }
}
