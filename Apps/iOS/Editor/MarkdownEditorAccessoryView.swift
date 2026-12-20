import UIKit

/// Keyboard accessory bar shown above the keyboard while editing, styled after
/// the system Notes editor: format actions are grouped into rounded "pill"
/// clusters inside a horizontally scrollable row (so nothing clips on a narrow
/// iPhone), with a pinned dismiss-keyboard button on the trailing edge that
/// stays put while the actions scroll under it.
final class MarkdownEditorAccessoryView: UIView {
    struct Action {
        let symbol: String
        let accessibilityLabel: String
        /// Stable id used to reflect active formatting state (e.g. "heading",
        /// "quote"); nil for actions that don't toggle a persistent state.
        var key: String? = nil
        let handler: () -> Void
    }

    private let scrollView = UIScrollView()
    private let groupsStack = UIStackView()
    /// Keyed buttons, so the editor can highlight the block format the caret sits
    /// in as the selection moves.
    private var buttonsByKey: [String: UIButton] = [:]

    /// `groups` is an array of button clusters; each cluster becomes one pill.
    init(groups: [[Action]], dismiss: @escaping () -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.barHeight))
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        groupsStack.axis = .horizontal
        groupsStack.spacing = 8
        groupsStack.alignment = .center
        groupsStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(groupsStack)

        for group in groups {
            groupsStack.addArrangedSubview(makePill(for: group))
        }

        let dismissButton = Self.pillButton(
            symbol: "keyboard.chevron.compact.down",
            accessibilityLabel: NSLocalizedString("Hide Keyboard", comment: ""),
            handler: dismiss
        )
        dismissButton.accessibilityIdentifier = "editor.hideKeyboard"
        let dismissPill = Self.wrapInPill([dismissButton])
        dismissPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dismissPill)

        NSLayoutConstraint.activate([
            dismissPill.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -10),
            dismissPill.centerYAnchor.constraint(equalTo: centerYAnchor),

            scrollView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: dismissPill.leadingAnchor, constant: -8),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            groupsStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            groupsStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            groupsStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            groupsStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            groupsStack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.barHeight)
    }

    static let barHeight: CGFloat = 52
    private static let pillHeight: CGFloat = 40

    /// Highlights the buttons whose keys are in `keys` (the block formats the
    /// caret currently sits in) and clears the rest.
    func setActiveKeys(_ keys: Set<String>) {
        for (key, button) in buttonsByKey {
            let active = keys.contains(key)
            var config = button.configuration
            config?.baseForegroundColor = active ? .tintColor : .label
            config?.background.backgroundColor = active ? UIColor.tintColor.withAlphaComponent(0.18) : .clear
            button.configuration = config
        }
    }

    private func makePill(for actions: [Action]) -> UIView {
        Self.wrapInPill(actions.map { action in
            let button = Self.pillButton(
                symbol: action.symbol,
                accessibilityLabel: action.accessibilityLabel,
                handler: action.handler
            )
            if let key = action.key { buttonsByKey[key] = button }
            return button
        })
    }

    private static func wrapInPill(_ buttons: [UIButton]) -> UIView {
        // A glass-material capsule, matching the system Notes toolbar pills, that
        // stays legible on both the iOS 26 glass accessory bar and the flat
        // accessory of earlier iOS.
        let pill = UIVisualEffectView(
            effect: UIAccessibility.isReduceTransparencyEnabled
                ? nil
                : UIBlurEffect(style: .systemChromeMaterial)
        )
        pill.layer.cornerRadius = pillHeight / 2
        pill.layer.cornerCurve = .continuous
        pill.clipsToBounds = true
        pill.translatesAutoresizingMaskIntoConstraints = false
        if UIAccessibility.isReduceTransparencyEnabled {
            pill.contentView.backgroundColor = .secondarySystemBackground
        }

        let stack = UIStackView(arrangedSubviews: buttons)
        stack.axis = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        pill.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            pill.heightAnchor.constraint(equalToConstant: pillHeight),
            stack.leadingAnchor.constraint(equalTo: pill.contentView.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: pill.contentView.trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: pill.contentView.centerYAnchor)
        ])
        return pill
    }

    private static func pillButton(
        symbol: String,
        accessibilityLabel: String,
        handler: @escaping () -> Void
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        )
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in handler() })
        // iPad trackpads get the standard hover highlight.
        button.isPointerInteractionEnabled = true
        button.accessibilityLabel = accessibilityLabel
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return button
    }
}
