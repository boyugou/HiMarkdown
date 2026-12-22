import PlatformKit
import UIKit

/// Keyboard accessory bar shown above the keyboard while editing, styled after
/// the system Notes editor: format actions are grouped into rounded "pill"
/// clusters inside a horizontally scrollable row (so nothing clips on a narrow
/// iPhone), with a pinned dismiss-keyboard button on the trailing edge that
/// stays put while the actions scroll under it. An edge with more actions
/// beyond it fades out, so the row does not look complete when it is not.
final class MarkdownEditorAccessoryView: UIView, UIScrollViewDelegate {
    struct Action {
        let symbol: String
        let accessibilityLabel: String
        /// Stable id used to reflect active formatting state (e.g. "heading",
        /// "quote"); nil for actions that don't toggle a persistent state.
        var key: String? = nil
        let handler: () -> Void
    }

    private let scrollView = UIScrollView()
    private let scrollContainer = UIView()
    private let edgeFade = CAGradientLayer()
    private let groupsStack = UIStackView()
    /// Keyed buttons, so the editor can highlight the block format the caret sits
    /// in as the selection moves.
    private var buttonsByKey: [String: UIButton] = [:]
    private var state: (active: Set<String>, unavailable: Set<String>)?

    /// `groups` is an array of button clusters; each cluster becomes one pill.
    init(groups: [[Action]], dismiss: @escaping () -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.barHeight))
        autoresizingMask = .flexibleWidth
        backgroundColor = .clear

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.delegate = self
        scrollContainer.translatesAutoresizingMaskIntoConstraints = false
        scrollContainer.addSubview(scrollView)
        addSubview(scrollContainer)
        edgeFade.startPoint = CGPoint(x: 0, y: 0.5)
        edgeFade.endPoint = CGPoint(x: 1, y: 0.5)
        scrollContainer.layer.mask = edgeFade

        groupsStack.axis = .horizontal
        groupsStack.spacing = Spacing.medium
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

            scrollContainer.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 10),
            scrollContainer.trailingAnchor.constraint(equalTo: dismissPill.leadingAnchor, constant: -8),
            scrollContainer.topAnchor.constraint(equalTo: topAnchor),
            scrollContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            scrollView.leadingAnchor.constraint(equalTo: scrollContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: scrollContainer.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: scrollContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: scrollContainer.bottomAnchor),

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

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollContainer.layoutIfNeeded()
        updateEdgeFade()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateEdgeFade() }

    private func updateEdgeFade() {
        let width = scrollContainer.bounds.width
        guard width > 0 else { return }
        let offset = scrollView.contentOffset.x
        let fadesLeft = offset > 1
        let fadesRight = offset < scrollView.contentSize.width - width - 1
        let edge = NSNumber(value: Double(min(Self.fadeWidth / width, 0.5)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edgeFade.frame = scrollContainer.bounds
        edgeFade.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        edgeFade.colors = [fadesLeft, false, false, fadesRight].map { fades in
            UIColor.black.withAlphaComponent(fades ? 0 : 1).cgColor
        }
        CATransaction.commit()
    }

    static let barHeight: CGFloat = 52
    private static let fadeWidth: CGFloat = 28
    private static let pillHeight: CGFloat = 40

    /// Highlights the formats the caret sits in and dims the ones that cannot
    /// apply there.
    func setState(active activeKeys: Set<String>, unavailable: Set<String>) {
        guard state?.active != activeKeys || state?.unavailable != unavailable else { return }
        state = (activeKeys, unavailable)
        for (key, button) in buttonsByKey {
            let active = activeKeys.contains(key)
            button.isEnabled = !unavailable.contains(key)
            button.isSelected = active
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
        stack.spacing = Spacing.xxSmall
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
        config.contentInsets = NSDirectionalEdgeInsets(
            top: Spacing.small, leading: Spacing.medium, bottom: Spacing.small, trailing: Spacing.medium
        )
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in handler() })
        // iPad trackpads get the standard hover highlight.
        button.isPointerInteractionEnabled = true
        button.accessibilityLabel = accessibilityLabel
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        return button
    }
}
