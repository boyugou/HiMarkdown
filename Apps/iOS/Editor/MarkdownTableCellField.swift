import UIKit
import EditorKit
import UniformTypeIdentifiers
import MarkdownRender

/// Keeps the grid's text inset while editing. Its accessory actions target the
/// cell; inheriting the document toolbar would format the underlying caret.
final class TableCellField: UITextView, UITextViewDelegate {
    var context: MarkdownEditorController.TableCellContext?
    var onCommit: ((TableCellField) -> Void)?
    var onCancel: (() -> Void)?
    var onNavigate: ((Bool) -> Void)?
    /// Covers the frozen reading text outside a viewport-limited editor.
    let readingMask = UIView()
    var horizontalTextInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    var minimumVerticalInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    private var revealCaretAfterEdit = false

    override func layoutSubviews() {
        let horizontal = min(horizontalTextInset, bounds.width / 2)
        if textContainerInset.left != horizontal || textContainerInset.right != horizontal {
            textContainerInset.left = horizontal
            textContainerInset.right = horizontal
        }
        super.layoutSubviews()
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        // A trailing Return has its own editable line even before it has a glyph.
        let height = max(font?.lineHeight ?? 0, used.maxY, layoutManager.extraLineFragmentRect.maxY)
        let vertical = max(minimumVerticalInset, (bounds.height - height) / 2)
        if abs(textContainerInset.top - vertical) > 0.01 || abs(textContainerInset.bottom - vertical) > 0.01 {
            textContainerInset.top = vertical
            textContainerInset.bottom = vertical
            // UIKit updates contentSize for the new insets in its next layout.
            setNeedsLayout()
            return
        }
        if revealCaretAfterEdit {
            revealCaretAfterEdit = false
            if height + 2 * vertical > bounds.height, isFirstResponder,
               let selection = selectedTextRange, selection.isEmpty {
                let caret = caretRect(for: selection.end)
                if caret.maxY > bounds.maxY {
                    let lastOffset = max(0, contentSize.height - bounds.height)
                    let offset = min(lastOffset, caret.maxY + minimumVerticalInset - bounds.height)
                    setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
                } else if caret.minY < bounds.minY {
                    setContentOffset(CGPoint(x: contentOffset.x, y: max(0, caret.minY - minimumVerticalInset)), animated: false)
                }
            }
        }
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        let plain = board.string ?? board.data(forPasteboardType: UTType.utf8TabSeparatedText.identifier)
            .flatMap { String(data: $0, encoding: .utf8) }
        guard let plain, let selection = selectedTextRange else { super.paste(sender); return }
        replace(selection, withText: MarkdownTablePaste.sanitizeForSingleCell(plain))
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let remaining = presses.filter { press in
            guard let key = press.key else { return true }
            return !handleCellKey(key.keyCode, modifiers: key.modifierFlags)
        }
        if !remaining.isEmpty { super.pressesBegan(remaining, with: event) }
    }

    /// Resolve the physical key together with its modifiers. Shift+Tab and
    /// Shift+Return share a character with their unmodified shortcuts.
    func handleCellKey(_ key: UIKeyboardHIDUsage, modifiers: UIKeyModifierFlags) -> Bool {
        let flags = modifiers.subtracting(.alphaShift)
        guard markedTextRange == nil, flags.isEmpty || flags == .shift else { return false }
        switch key {
        case .keyboardTab:
            onNavigate?(flags.isEmpty)
        case .keyboardReturnOrEnter, .keypadEnter:
            if flags.isEmpty {
                onCommit?(self)
            } else if let selection = selectedTextRange {
                replace(selection, withText: "\n")
            }
        case .keyboardEscape where flags.isEmpty:
            onCancel?()
        default:
            return false
        }
        return true
    }

    init(context: MarkdownEditorController.TableCellContext) {
        self.context = context
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer()
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        container.lineBreakMode = MarkdownTableGridLayout.cellLineBreakMode
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        super.init(frame: context.cellRect.insetBy(dx: 1, dy: 1), textContainer: container)
        delegate = self
        textContainerInset = .zero
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = false
        showsHorizontalScrollIndicator = false
        accessibilityIdentifier = "table-cell.editor"
        readingMask.isUserInteractionEnabled = false
        // Cell input is plain Markdown text; smart substitutions would change
        // literal quotes and delimiters before the source edit is applied.
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
        let cancel = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.onCancel?() })
        cancel.accessibilityIdentifier = "table-cell.cancel"
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            self.onCommit?(self)
        })
        done.accessibilityIdentifier = "table-cell.done"
        let previous = navigationItem(forward: false, symbol: "chevron.backward", label: NSLocalizedString("Previous Cell", comment: ""))
        previous.isEnabled = context.displayRow > 0 || context.displayColumn > 0
        let atEnd = context.displayRow == context.displayRowCount - 1 && context.displayColumn == context.columnCount - 1
        let next = navigationItem(forward: true, symbol: atEnd ? "plus" : "chevron.forward",
                                  label: atEnd ? NSLocalizedString("Insert Row Below", comment: "") : NSLocalizedString("Next Cell", comment: ""))
        inputAccessoryView = TableCellAccessoryView(previous: previous, next: next, cancel: cancel, done: done)
    }

    private func navigationItem(forward: Bool, symbol: String, label: String) -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(systemName: symbol), primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            // An explicit toolbar tap accepts the visible candidate, like Done.
            // Hardware Tab belongs to the input method while it is composing.
            if self.markedTextRange != nil { self.unmarkText() }
            self.onNavigate?(forward)
        })
        item.accessibilityIdentifier = forward ? "table-cell.next" : "table-cell.previous"
        item.accessibilityLabel = label
        return item
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    override func removeFromSuperview() {
        // Resigning first responder can synchronously send didEndEditing.
        // Dismissed buttons and key commands must also lose their target.
        onCommit = nil
        onNavigate = nil
        onCancel = nil
        readingMask.removeFromSuperview()
        super.removeFromSuperview()
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        inputAccessoryView?.tintColor = tintColor
    }

    func textViewDidChange(_ textView: UITextView) {
        revealCaretAfterEdit = true
        setNeedsLayout()
    }
    func textViewDidEndEditing(_ textView: UITextView) { onCommit?(self) }
}

/// Native toolbar buttons can extend beyond a 44pt toolbar on current iOS.
/// Give them room above the screen edge when a hardware keyboard is connected.
private final class TableCellAccessoryView: UIView {
    init(previous: UIBarButtonItem, next: UIBarButtonItem, cancel: UIBarButtonItem, done: UIBarButtonItem) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 64))
        autoresizingMask = .flexibleWidth
        let toolbar = UIToolbar()
        let space = UIBarButtonItem(systemItem: .flexibleSpace)
        func placeActions(for width: UIUserInterfaceSizeClass) {
            // On iPad the accessory spans both panes. Keep the actions together
            // on the document side when the Files sidebar is visible.
            toolbar.items = width == .regular ? [space, previous, next, cancel, done] : [previous, next, space, cancel, done]
        }
        placeActions(for: traitCollection.horizontalSizeClass)
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (view: TableCellAccessoryView, _: UITraitCollection) in
            placeActions(for: view.traitCollection.horizontalSizeClass)
        }
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toolbar)
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            toolbar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("unused") }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 64) }
}
