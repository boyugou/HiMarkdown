import PlatformKit
import UIKit

/// One control of the bar above the keyboard, or of the iPad's shortcut bar.
struct KeyboardBarItem {
    let id: String
    let symbol: String
    let label: String
    var value: String?
    var isActive = false
    var isEnabled = true
    /// Finishes what the person is doing. Drawn in the accent color.
    var isProminent = false
    var action: (() -> Void)?
    /// Opens on a tap when there is no action, otherwise on a touch and hold.
    var menu: UIMenu?
}

/// The bar above the keyboard on iPhone: a single capsule in the system's bar
/// material whose controls share the width, so all of them are always visible.
final class KeyboardBar: UIView {
    /// The controls for the bar's width. `isRoomy` is true where an iPhone on
    /// its side leaves space for more than the essential ones.
    private let items: (_ isRoomy: Bool) -> [KeyboardBarItem]
    /// The color of the page, into which the text fades behind a floating bar.
    private let pageColor: () -> UIColor?
    private let fade = PageFade()
    private let background = KeyboardBar.makeBackground()
    private let row = UIStackView()
    private var buttons: [KeyboardBarButton] = []
    private var isRoomy = false

    private static let controlHeight: CGFloat = 48
    /// The most controls that fit next to each other at 44 points each.
    private static let roomyWidth: CGFloat = 44 * 14

    init(pageColor: @escaping () -> UIColor?, items: @escaping (_ isRoomy: Bool) -> [KeyboardBarItem]) {
        self.pageColor = pageColor
        self.items = items
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: Self.height))
        autoresizingMask = .flexibleWidth
        if Self.floats {
            fade.frame = bounds
            fade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(fade)
        }
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        background.contentView.addSubview(row)
        addInteraction(UILargeContentViewerInteraction())

        let floats = Self.floats
        let side = floats ? Spacing.medium : 0
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor, constant: floats ? Spacing.xSmall : 0),
            background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: floats ? -Spacing.medium : 0),
            background.leadingAnchor.constraint(
                equalTo: floats ? safeAreaLayoutGuide.leadingAnchor : leadingAnchor, constant: side
            ),
            background.trailingAnchor.constraint(
                equalTo: floats ? safeAreaLayoutGuide.trailingAnchor : trailingAnchor, constant: -side
            ),
            row.topAnchor.constraint(equalTo: background.contentView.topAnchor),
            row.bottomAnchor.constraint(equalTo: background.contentView.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: background.contentView.safeAreaLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: background.contentView.safeAreaLayoutGuide.trailingAnchor)
        ])
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static var height: CGFloat { controlHeight + (floats ? Spacing.xSmall + Spacing.medium : 0) }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    /// Shows the current state. A control keeps its button, and with it its
    /// place under a finger or the VoiceOver cursor, while its id stays.
    func reload() {
        let current = items(isRoomy)
        if current.map(\.id) != buttons.map(\.id) {
            let existing = Dictionary(uniqueKeysWithValues: buttons.map { ($0.id, $0) })
            buttons.forEach { $0.removeFromSuperview() }
            buttons = current.map { existing[$0.id] ?? KeyboardBarButton(id: $0.id) }
            buttons.forEach(row.addArrangedSubview)
        }
        for (button, item) in zip(buttons, current) { button.item = item }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        fade.pageColor = pageColor() ?? .systemBackground
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width - safeAreaInsets.left - safeAreaInsets.right - 2 * Spacing.medium
        let roomy = width >= Self.roomyWidth
        guard roomy != isRoomy else { return }
        isRoomy = roomy
        reload()
    }

    /// The keyboard has round corners and floating bars from iOS 26 on. Before,
    /// a bar continues the keyboard's surface from edge to edge.
    private static var floats: Bool {
        if #available(iOS 26, *) { true } else { false }
    }

    private static func makeBackground() -> UIVisualEffectView {
        guard #available(iOS 26, *) else {
            return UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        }
        let view = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        view.cornerConfiguration = .capsule()
        return view
    }
}

/// Lines of text do not show between a floating bar and the keyboard, and only
/// faintly behind the bar.
private final class PageFade: UIView {
    var pageColor: UIColor = .systemBackground { didSet { updateColors() } }

    override static var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PageFade, _) in view.updateColors() }
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func updateColors() {
        let color = pageColor.resolvedColor(with: traitCollection)
        let gradient = layer as? CAGradientLayer
        gradient?.colors = [0, 0.9, 1].map { color.withAlphaComponent($0).cgColor }
        gradient?.locations = [0, 0.35, 0.8]
    }
}

private final class KeyboardBarButton: UIButton {
    let id: String
    var item: KeyboardBarItem? { didSet { itemDidChange() } }

    init(id: String) {
        self.id = id
        super.init(frame: .zero)
        accessibilityIdentifier = id
        showsLargeContentViewer = true
        isPointerInteractionEnabled = true
        preferredMenuElementOrder = .fixed
        addAction(UIAction { [weak self] _ in self?.item?.action?() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func itemDidChange() {
        guard let item else { return }
        var look = UIButton.Configuration.plain()
        look.image = UIImage(
            systemName: item.symbol,
            withConfiguration: UIImage.SymbolConfiguration(
                pointSize: 18,
                weight: item.isProminent
                    ? .semibold
                    : .regular
            )
        )
        look.contentInsets = .zero
        look.baseForegroundColor = item.isActive || item.isProminent ? .tintColor : .label
        look.background.backgroundColor = item.isActive ? .tintColor.withAlphaComponent(0.16) : .clear
        look.background.cornerRadius = CornerRadius.card
        look.background.backgroundInsets = NSDirectionalEdgeInsets(
            top: Spacing.small, leading: Spacing.xxSmall, bottom: Spacing.small, trailing: Spacing.xxSmall
        )
        configuration = look
        isEnabled = item.isEnabled
        isSelected = item.isActive
        accessibilityLabel = item.label
        accessibilityValue = item.value
        largeContentTitle = item.label
        largeContentImage = look.image
        menu = item.menu
        showsMenuAsPrimaryAction = item.menu != nil && item.action == nil
    }
}
