import AppKit

/// A small floating control strip shown above the table the caret is in,
/// a contextual table toolbar: column alignment, row/column
/// insert and delete. Each button posts the same notification the Format →
/// Table menu commands use, so behavior stays in one place.
final class MarkdownTableToolbar: NSView {
    private struct Item {
        let symbol: String
        let notification: Notification.Name
    }

    private static let items: [Item] = [
        Item(symbol: "text.alignleft", notification: .alignHiMarkdownTableColumnLeft),
        Item(symbol: "text.aligncenter", notification: .alignHiMarkdownTableColumnCenter),
        Item(symbol: "text.alignright", notification: .alignHiMarkdownTableColumnRight),
        // separator handled by spacing
        Item(symbol: "arrow.up.to.line", notification: .insertHiMarkdownTableRowAbove),
        Item(symbol: "arrow.down.to.line", notification: .insertHiMarkdownTableRowBelow),
        Item(symbol: "arrow.left.to.line", notification: .insertHiMarkdownTableColumnLeft),
        Item(symbol: "arrow.right.to.line", notification: .insertHiMarkdownTableColumnRight),
        Item(symbol: "trash", notification: .deleteHiMarkdownTableRow),
        Item(symbol: "trash.slash", notification: .deleteHiMarkdownTableColumn),
        Item(symbol: "arrow.up", notification: .moveHiMarkdownTableRowUp),
        Item(symbol: "arrow.down", notification: .moveHiMarkdownTableRowDown),
        Item(symbol: "arrow.left", notification: .moveHiMarkdownTableColumnLeft),
        Item(symbol: "arrow.right", notification: .moveHiMarkdownTableColumnRight),
    ]

    private let stack = NSStackView()

    /// The strip's content width, measured once at construction. The button set
    /// is fixed, so the width is a constant; caching it lets `fittingWidth()`
    /// answer without a layout pass.
    private var measuredContentWidth: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 1
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.borderWidth = 1
        configure()
    }

    override var isFlipped: Bool { true }

    /// Refresh layer colors when the appearance (light/dark) changes.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceColors()
    }

    private func configure() {
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 5, bottom: 3, right: 5)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (index, item) in Self.items.enumerated() {
            guard let command = AppCommandDefinition.tableCommands.first(where: { $0.notificationName == item.notification }) else {
                assertionFailure("Missing table command for \(item.notification.rawValue)")
                continue
            }
            // Visual grouping: a little extra gap after the alignment trio.
            if index == 3 || index == 7 {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                spacer.widthAnchor.constraint(equalToConstant: 6).isActive = true
                stack.addArrangedSubview(spacer)
            }
            stack.addArrangedSubview(makeButton(item, command: command))
        }
        applyAppearanceColors()
        // Measure the fixed strip once, here at construction, rather than on the
        // selection path. `fittingSize` solves the stack's constraints without
        // forcing a subtree layout pass.
        let size = stack.fittingSize
        measuredContentWidth = size.width
        if frame.size == .zero { setFrameSize(size) }
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func makeButton(_ item: Item, command: AppCommandDefinition) -> NSButton {
        let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: command.accessibilityLabel)
        let button = TableToolbarButton(image: image ?? NSImage(), target: self, action: #selector(buttonTapped(_:)))
        button.bezelStyle = .accessoryBar
        button.isBordered = false
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = command.helpText
        button.setAccessibilityLabel(command.accessibilityLabel)
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        button.identifier = NSUserInterfaceItemIdentifier(item.notification.rawValue)
        return button
    }

    private func applyAppearanceColors() {
        let isDark = effectiveAppearance.isDark
        layer?.backgroundColor = (isDark ? NSColor(calibratedWhite: 0.18, alpha: 0.98)
                                         : NSColor(calibratedWhite: 0.99, alpha: 0.98)).cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = isDark ? 0.4 : 0.18
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -1)
    }

    @objc private func buttonTapped(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue else { return }
        // The command commits the active draft and resolves its cell. Moving
        // focus first would close the draft and lose the command's target.
        let textView = superview as? NSTextView
        let editor = textView as? MarkdownTextView
        if let textView, editor?.activeTableCellField == nil, window?.firstResponder !== textView {
            window?.makeFirstResponder(textView)
        }
        NotificationCenter.default.post(name: Notification.Name(raw), object: nil)
        if let textView, editor?.activeTableCellField == nil, window?.firstResponder !== textView {
            window?.makeFirstResponder(textView)
        }
    }

    /// Intrinsic width of the button strip.
    ///
    /// Answered from the width measured at construction so positioning the strip
    /// on a selection change never forces a `layoutSubtreeIfNeeded()` pass. That
    /// forced pass, run from the selection/edit callbacks that call
    /// `updateTableToolbar()`, could re-enter AppKit's in-flight constraint update
    /// (the strip is an Auto Layout subtree inside the springs-and-struts text
    /// view) and drive the runaway `_postWindowNeedsUpdateConstraints` recursion.
    /// Falls back to a live `fittingSize` solve — still no forced layout — only if
    /// the construction-time measurement came back empty.
    func fittingWidth() -> CGFloat {
        measuredContentWidth > 0 ? measuredContentWidth : stack.fittingSize.width
    }
}

private final class TableToolbarButton: NSButton {
    override var acceptsFirstResponder: Bool {
        // Keep mouse actions on the current cell field. Keyboard access can
        // still focus the button itself.
        NSApp.currentEvent?.type != .leftMouseDown && super.acceptsFirstResponder
    }
}
