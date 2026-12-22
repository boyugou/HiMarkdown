import AppKit
import MarkdownRender
import PlatformKit

/// The table's most-used commands and the Format → Table actions in a native menu.
final class MarkdownTableToolbar: NSView {
    struct Anchor {
        let table: NSRect
        let textColumnRight: CGFloat
        let activeRow: NSRect?
        let topInsetStart: CGFloat?
    }

    private static let primaryCommands: [(id: String, symbol: String)] = [
        ("table-align-column-left", "text.alignleft"),
        ("table-align-column-center", "text.aligncenter"),
        ("table-align-column-right", "text.alignright"),
        ("table-insert-row-below", "arrow.down.to.line"),
    ]
    private static let commands = Dictionary(
        uniqueKeysWithValues: AppCommandDefinition.tableCommands
            .map { ($0.id, $0) }
    )
    private static let inset: CGFloat = 4
    private static let buttonWidth: CGFloat = 28
    private static let groupSpacing: CGFloat = 4
    private static let marginGap: CGFloat = 3
    static let height: CGFloat = 28

    private var primaryButtons: [NSButton] = []
    private lazy var actionsButton = makeButton(
        symbol: "ellipsis",
        label: L("Table"),
        action: #selector(showActions(_:))
    )
    private var menuOnly = false
    private var palette: ThemePalette = EditorRenderSettings.default.palette
    private var anchor: Anchor?
    var hasAnchor: Bool { anchor != nil }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override var isFlipped: Bool { true }

    private func configure() {
        wantsLayer = true
        layer?.cornerRadius = CornerRadius.panel
        layer?.borderWidth = 1
        primaryButtons = Self.primaryCommands.compactMap { item in
            guard let command = Self.commands[item.id] else { return nil }
            let button = makeButton(
                symbol: item.symbol,
                label: command.accessibilityLabel,
                action: #selector(primaryTapped(_:))
            )
            button.toolTip = command.helpText
            button.identifier = NSUserInterfaceItemIdentifier(item.id)
            return button
        }
        actionsButton.identifier = NSUserInterfaceItemIdentifier("table-actions")
        actionsButton.setAccessibilityRole(.menuButton)
        if frame.size == .zero { setFrameSize(NSSize(width: fittingWidth(), height: Self.height)) }
        applyAppearanceColors()
    }

    private func makeButton(symbol: String, label: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        let button = TableToolbarButton(image: image ?? NSImage(), target: self, action: action)
        button.bezelStyle = .accessoryBar
        button.isBordered = false
        button.imageScaling = .scaleProportionallyDown
        button.setAccessibilityLabel(label)
        button.toolTip = label
        addSubview(button)
        return button
    }

    override func layout() {
        super.layout()
        var x = Self.inset
        if !menuOnly {
            for (index, button) in primaryButtons.enumerated() {
                if index == 3 { x += Self.groupSpacing }
                button.frame = NSRect(x: x, y: 0, width: Self.buttonWidth, height: bounds.height)
                x += Self.buttonWidth
            }
            x += Self.groupSpacing
        }
        actionsButton.frame = NSRect(x: x, y: 0, width: Self.buttonWidth, height: bounds.height)
    }

    func updatePalette(_ palette: ThemePalette) {
        guard palette != self.palette else { return }
        self.palette = palette
        appearance = palette.theme.prefersDarkAppearance.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
        applyAppearanceColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearanceColors()
    }

    private func applyAppearanceColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.isDark
            let canvas = palette.color(.background)
            let ink = palette.color(.text)
            let surface = canvas.blended(withFraction: 0.045, of: ink) ?? canvas
            layer?.backgroundColor = surface.cgColor
            layer?.borderColor = ink.withAlphaComponent(0.23).cgColor
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = dark ? 0.32 : 0.13
            layer?.shadowRadius = 6
            layer?.shadowOffset = CGSize(width: 0, height: -1)
            for button in subviews.compactMap({ $0 as? NSButton }) {
                button.contentTintColor = ink
            }
        }
    }

    private var expandedWidth: CGFloat {
        Self.inset * 2 + CGFloat(primaryButtons.count + 1) * Self.buttonWidth + Self.groupSpacing * 2
    }

    /// Width follows the current presentation and never enters a layout pass.
    func fittingWidth() -> CGFloat {
        menuOnly ? Self.buttonWidth + Self.inset * 2 : expandedWidth
    }

    func position(anchor: Anchor, within viewport: NSRect) {
        self.anchor = anchor
        updateViewport(viewport)
    }

    func clearAnchor() {
        anchor = nil
        hideForPlacement()
    }

    /// Reposition during scroll/resize without touching TextKit or measuring views.
    func updateViewport(_ viewport: NSRect) {
        guard let anchor, let placement = placement(for: anchor, in: viewport) else {
            hideForPlacement()
            return
        }
        if menuOnly != placement.compact {
            menuOnly = placement.compact
            if menuOnly, primaryButtons.contains(where: { $0 === window?.firstResponder }),
               window?.makeFirstResponder(actionsButton) != true {
                returnFocusToEditor()
            }
            for button in primaryButtons { button.isHidden = menuOnly }
            needsLayout = true
        }
        if frame != placement.frame { frame = placement.frame }
        if isHidden { isHidden = false }
    }

    private func hideForPlacement() {
        guard !isHidden else { return }
        let toolbarHasFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
        isHidden = true
        if toolbarHasFocus { returnFocusToEditor() }
    }

    private func returnFocusToEditor() {
        guard let editor = superview as? NSTextView else { return }
        let cell = (editor as? MarkdownTextView)?.activeTableCellField
        window?.makeFirstResponder((cell as NSResponder?) ?? editor)
    }

    private func placement(for anchor: Anchor, in viewport: NSRect) -> (frame: NSRect, compact: Bool)? {
        let inset = Self.inset
        let height = Self.height
        let compactWidth = Self.buttonWidth + 2 * inset
        guard viewport.intersects(anchor.table), viewport.height >= height + 2 * inset else { return nil }
        if let row = anchor.activeRow, !viewport.intersects(row) { return nil }
        let right = viewport.maxX - inset
        let above = anchor.table.minY - height - inset
        if let start = anchor.topInsetStart,
           above >= max(start, viewport.minY + inset),
           above + height <= viewport.maxY - inset,
           viewport.width >= compactWidth + 2 * inset {
            let compact = viewport.width < expandedWidth + 2 * inset
            let width = compact ? compactWidth : expandedWidth
            let x = max(viewport.minX + inset, min(anchor.table.maxX - width, right - width))
            return (NSRect(x: x, y: above, width: width, height: height), compact)
        }

        // Keep actions beside the current row, entirely outside the writing
        // column. The compact button exposes all commands in its menu.
        let gap = Self.marginGap
        let x = max(viewport.minX + gap, max(anchor.textColumnRight, anchor.table.maxX) + gap)
        let availableWidth = viewport.maxX - gap - x
        guard availableWidth >= compactWidth else { return nil }
        let compact = availableWidth < expandedWidth
        let rowTop = anchor.activeRow.map { $0.midY - height / 2 } ?? anchor.table.minY
        let y = max(viewport.minY + inset, min(rowTop, viewport.maxY - height - inset))
        return (NSRect(x: x, y: y, width: compact ? compactWidth : expandedWidth, height: height), compact)
    }

    func makeActionsMenu() -> NSMenu {
        let menu = NSMenu(title: L("Table"))
        let directIDs = menuOnly ? Set<String>() : Set(Self.primaryCommands.map(\.id))
        for section in AppCommandMenuSection.tableFormatMenu {
            let commands = section.commands.filter { !directIDs.contains($0.id) }
            guard !commands.isEmpty else { continue }
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            for command in commands {
                let item = NSMenuItem(title: L(command.title), action: #selector(menuTapped(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = command.id
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func showActions(_ button: NSButton) {
        let y = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        makeActionsMenu().popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: y), in: button)
    }

    @objc private func menuTapped(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        perform(id)
    }

    @objc private func primaryTapped(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        perform(id)
    }

    private func perform(_ id: String) {
        guard !isHidden, let command = Self.commands[id], let textView = superview as? NSTextView else { return }
        let editor = textView as? MarkdownTextView
        // Table edits consume the live cell draft before focus returns to
        // the document. Menu tracking leaves the native editor installed.
        if editor?.activeTableCellField == nil, window?.firstResponder !== textView {
            window?.makeFirstResponder(textView)
        }
        command.perform()
        if editor?.activeTableCellField == nil, window?.firstResponder !== textView {
            window?.makeFirstResponder(textView)
        }
    }
}

private final class TableToolbarButton: NSButton {
    override var acceptsFirstResponder: Bool {
        // A click keeps the active cell intact, while keyboard navigation can
        // focus a button and activate it with the native key handling.
        NSApp.currentEvent?.type != .leftMouseDown && super.acceptsFirstResponder
    }
}
