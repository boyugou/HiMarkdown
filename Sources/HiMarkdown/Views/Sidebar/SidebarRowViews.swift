import AppKit
import PlatformKit

/// The list with the keys and the menu commands that it takes while it has the
/// keyboard. Undo is about files then, and not about the text of the document.
final class SidebarOutlineView: NSOutlineView {
    var activateSelection: () -> Void = {}
    var lostFocus: () -> Void = {}
    var fileUndo: SidebarUndo?
    var undoFileChange: () -> Void = {}
    var redoFileChange: () -> Void = {}
    /// Returns false if nothing is selected that can go there.
    var moveSelectionToTrash: () -> Bool = { false }

    var hasKeyboard: Bool { window?.firstResponder === self }
    /// Where the arrow keys go on while nothing is selected, because the selected file is gone.
    var place: Int?

    @objc func undo(_ sender: Any?) { undoFileChange() }
    @objc func redo(_ sender: Any?) { redoFileChange() }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo):
            (item as? NSMenuItem)?.title = fileUndo?.undoTitle ?? ""
            return fileUndo?.canUndo == true
        case #selector(redo):
            (item as? NSMenuItem)?.title = fileUndo?.redoTitle ?? ""
            return fileUndo?.canRedo == true
        default:
            return super.validateUserInterfaceItem(item)
        }
    }

    override func keyDown(with event: NSEvent) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        switch event.charactersIgnoringModifiers {
        case "\r" where isPlain, "\u{3}" where isPlain: activateSelection()
        case "\u{F700}" where isPlain && selectBesidePlace(above: true): break
        case "\u{F701}" where isPlain && selectBesidePlace(above: false): break
        default: super.keyDown(with: event)
        }
    }

    private func selectBesidePlace(above: Bool) -> Bool {
        guard selectedRow < 0, let place else { return false }
        let start = min(max(place, 0), numberOfRows)
        let before = Array((0..<start).reversed()), after = Array(start..<numberOfRows)
        guard let row = (above ? before + after : after + before).first(where: { row in
            item(atRow: row).map { delegate?.outlineView?(self, shouldSelectItem: $0) ?? true } ?? false
        }) else { return false }
        selectRowIndexes([row], byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }

    /// In a text, ⌘⌫ deletes to the beginning of the line, so it is no command of the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard hasKeyboard, event.charactersIgnoringModifiers == "\u{7F}",
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        // Holding the keys must not empty the folder.
        return event.isARepeat || moveSelectionToTrash()
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        lostFocus()
        return true
    }
}

/// A document, file, or folder.
final class SidebarRowView: NSTableCellView {
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let editedMark = NSImageView()
    private let closeButton = NSButton()
    private var close: () -> Void = {}
    private var isActive = false
    private var canClose = false
    private var isEdited = false
    private var isHovered = false { didSet { updateTrailingControls() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        imageView = icon
        textField = title
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.lineBreakMode = .byTruncatingTail
        detail.textColor = .secondaryLabelColor
        detail.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        detail.setContentHuggingPriority(.init(200), for: .horizontal)
        icon.setAccessibilityElement(false)

        editedMark.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: L("Unsaved changes"))?
            .withSymbolConfiguration(.init(pointSize: 6, weight: .regular))
        editedMark.contentTintColor = .secondaryLabelColor
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        closeButton.isBordered = false
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = L("Close tab")
        closeButton.target = self
        closeButton.action = #selector(closeClicked)

        for view in [icon, title, detail, editedMark, closeButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.xxSmall),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Spacing.small),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: Spacing.small),
            detail.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            detail.trailingAnchor.constraint(equalTo: editedMark.leadingAnchor, constant: -Spacing.xSmall),
            editedMark.widthAnchor.constraint(equalToConstant: 16),
            editedMark.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.xxSmall),
            editedMark.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.centerXAnchor.constraint(equalTo: editedMark.centerXAnchor),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16)
        ])
        updateTrailingControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ item: SidebarItem, isActive: Bool, close: @escaping () -> Void) {
        self.isActive = isActive
        self.close = close
        title.stringValue = item.title
        toolTip = item.url.map { ($0.path as NSString).abbreviatingWithTildeInPath }
        title.textColor = item.kind == .emptyFolder ? .secondaryLabelColor : .labelColor
        icon.image = Self.symbol(for: item).flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        if case .document(let document) = item.kind {
            detail.stringValue = document.detail ?? ""
            canClose = true
            isEdited = document.isEdited
            setAccessibilityCustomActions([NSAccessibilityCustomAction(name: L("Close tab")) { [weak self] in
                self?.close()
                return true
            }])
        } else {
            detail.stringValue = ""
            canClose = false
            isEdited = false
            setAccessibilityCustomActions([])
        }
        closeButton.setAccessibilityLabel(String(format: L("Close %@"), item.title))
        updateFonts()
        updateTrailingControls()
    }

    /// The system sets the size that the person chose for sidebars here.
    override var rowSizeStyle: NSTableView.RowSizeStyle {
        didSet { updateFonts() }
    }

    private func updateFonts() {
        let size = title.font?.pointSize ?? NSFont.systemFontSize
        title.font = .systemFont(ofSize: size, weight: isActive ? .semibold : .regular)
        detail.font = .systemFont(ofSize: size - 2)
    }

    private func updateTrailingControls() {
        closeButton.isHidden = !canClose || !isHovered
        editedMark.isHidden = !isEdited || !closeButton.isHidden
    }

    @objc private func closeClicked() { close() }

    private static func symbol(for item: SidebarItem) -> String? {
        switch item.kind {
        case .document, .file: "doc.text"
        case .directory: "folder"
        case .openFolder: "folder.badge.plus"
        case .openFiles, .folder, .emptyFolder: nil
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self
        ))
        // Rows move under a pointer that rests, for example after closing one.
        if let window, !isHiddenOrHasHiddenAncestor {
            isHovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}

/// The title of a section with the button that belongs to it.
final class SidebarHeaderView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    private let button = NSButton()
    private let action: (NSButton) -> Void

    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    init(symbol: String, label accessibilityLabel: String, action: @escaping (NSButton) -> Void) {
        self.action = action
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibilityLabel)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = accessibilityLabel
        button.target = self
        button.action = #selector(buttonClicked)
        for view in [label, button] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.xxSmall),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: Spacing.xSmall),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.xxSmall),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 20),
            button.heightAnchor.constraint(equalToConstant: 20)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func buttonClicked() { action(button) }
}
