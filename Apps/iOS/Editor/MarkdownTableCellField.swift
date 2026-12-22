import EditorKit
import MarkdownRender
import UIKit
import UniformTypeIdentifiers

/// Keeps the grid's text inset while editing. Its accessory actions target the
/// cell; inheriting the document toolbar would format the underlying caret.
final class TableCellField: UITextView, UITextViewDelegate {
    enum CommitReason { case editingEnded, done, returnKey }

    var context: MarkdownEditorController.TableCellContext?
    var onCommit: ((TableCellField, CommitReason) -> Void)?
    var onCancel: (() -> Void)?
    var onNavigate: ((Bool) -> Void)?
    private var onDocumentHistory: ((TableCellField, Bool) -> Bool)?
    private var redoItem: UIBarButtonItem?
    /// Covers the frozen reading text outside a viewport-limited editor.
    let readingMask = UIView()
    var horizontalTextInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    var minimumVerticalInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    /// Where the grid drew the cell. A longer draft makes the field taller than
    /// that, up to `maximumHeight`. Until it is saved it covers the rows below,
    /// or those above where the document ends at `bottom`.
    private(set) var cellFrame: CGRect = .zero
    private var maximumHeight: CGFloat = 0
    private var bottom: CGFloat = 0
    /// The field became taller or shorter, so its caret may have left the screen.
    var onHeightChange: (() -> Void)?

    func place(in cell: CGRect, maximumHeight: CGFloat, bottom: CGFloat) {
        cellFrame = cell
        self.maximumHeight = maximumHeight
        self.bottom = bottom
        frame = CGRect(origin: cell.origin, size: CGSize(width: cell.width, height: min(cell.height, maximumHeight)))
        setNeedsLayout()
    }

    private var revealCaretAfterEdit = false
    private let draftStyler = MarkdownTableDraftStyler()
    private var draftRenderer: MarkdownAttributeRenderer?
    private var baseFont: UIFont?
    private var draftUpdateScheduled = false
    private var isSettingMarkedText = false
    private var isEndingEditing = false

    func setDraftRenderer(_ renderer: MarkdownAttributeRenderer) {
        draftRenderer = renderer
        refreshDraftAppearance()
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        isSettingMarkedText = true
        super.setMarkedText(markedText, selectedRange: selectedRange)
        isSettingMarkedText = false
        scheduleDraftUpdate()
    }

    override func unmarkText() {
        super.unmarkText()
        draftStyler.invalidate()
        scheduleDraftUpdate()
    }

    private func scheduleDraftUpdate() {
        guard !draftUpdateScheduled else { return }
        draftUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            draftUpdateScheduled = false
            refreshDraftAppearance()
        }
    }

    private func refreshDraftAppearance() {
        guard markedTextRange == nil, !isSettingMarkedText, let context, let renderer = draftRenderer else { return }
        let changed = draftStyler.update(
            textStorage, renderer: renderer, selection: selectedRange, isHeader: context.isHeader,
            scale: context.scale, alignment: context.textAlignment, undoManager: undoManager
        )
        let font = renderer.bodyFont(
            ofSize: CGFloat(renderer.settings.bodyFontSize) * context.scale,
            weight: context.isHeader ? .semibold : .regular
        )
        baseFont = font
        let typing = MarkdownTableDraftStyler.typingAttributes(
            typingAttributes,
            in: textStorage,
            at: selectedRange,
            font: font,
            color: renderer.settings.palette.color(.text)
        )
        if !NSDictionary(dictionary: typing)
            .isEqual(NSDictionary(dictionary: typingAttributes)) { typingAttributes = typing }
        if changed {
            revealCaretAfterEdit = true
            setNeedsLayout()
        }
    }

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
        let lineHeight = (baseFont ?? font)?.lineHeight ?? 0
        let height = max(lineHeight, used.maxY, layoutManager.extraLineFragmentRect.maxY)
        // Rounding makes a line a little taller than its row. That is no new line.
        let needed = ceil(height + 2 * minimumVerticalInset)
        let fitting = min(maximumHeight, needed > cellFrame.height + lineHeight / 2 ? needed : cellFrame.height)
        if maximumHeight > 0, abs(frame.height - fitting) > 0.5 {
            let top = fitting > cellFrame.height ? max(0, min(cellFrame.minY, bottom - fitting)) : cellFrame.minY
            frame = CGRect(x: cellFrame.minX, y: top, width: cellFrame.width, height: fitting)
            setNeedsLayout()
            onHeightChange?()
            return
        }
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
                    setContentOffset(
                        CGPoint(x: contentOffset.x, y: max(0, caret.minY - minimumVerticalInset)),
                        animated: false
                    )
                }
            }
        }
    }

    /// A touch and hold selects the word under it, as it does in the document.
    func selectWordAtCaret() {
        guard let caret = selectedTextRange?.start else { return }
        let word = [UITextStorageDirection.forward, .backward].lazy.compactMap {
            self.tokenizer.rangeEnclosingPosition(
                caret,
                with: .word,
                inDirection: UITextDirection(rawValue: $0.rawValue)
            )
        }.first
        if let word { selectedTextRange = word }
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        let plain = board.string ?? board.data(forPasteboardType: UTType.utf8TabSeparatedText.identifier)
            .flatMap { String(data: $0, encoding: .utf8) }
        guard let plain, let selection = selectedTextRange else { super.paste(sender); return }
        replace(selection, withText: MarkdownTablePaste.sanitizeForSingleCell(plain))
    }

    override func deleteBackward() {
        if !revealAdjacentDelimiter(forward: false) { super.deleteBackward() }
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
        if key == .keyboardZ, flags == .command || flags == [.command, .shift] {
            return onDocumentHistory?(self, flags.contains(.shift)) == true
        }
        guard markedTextRange == nil, flags.isEmpty || flags == .shift else { return false }
        switch key {
        case .keyboardDeleteForward where flags.isEmpty:
            return revealAdjacentDelimiter(forward: true)
        case .keyboardTab:
            onNavigate?(flags.isEmpty)
        case .keyboardReturnOrEnter, .keypadEnter:
            if flags.isEmpty {
                onCommit?(self, .returnKey)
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
        let cancel = UIBarButtonItem(
            systemItem: .cancel,
            primaryAction: UIAction { [weak self] _ in self?.onCancel?() }
        )
        cancel.accessibilityIdentifier = "table-cell.cancel"
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            self.onCommit?(self, .done)
        })
        done.accessibilityIdentifier = "table-cell.done"
        let previous = navigationItem(
            forward: false,
            symbol: "chevron.backward",
            label: NSLocalizedString("Previous Cell", comment: "")
        )
        previous.isEnabled = context.displayRow > 0 || context.displayColumn > 0
        let atEnd = context.displayRow == context.displayRowCount - 1 && context.displayColumn == context
            .columnCount - 1
        let next = navigationItem(
            forward: true,
            symbol: atEnd ? "plus" : "chevron.forward",
            label: atEnd
                ? NSLocalizedString("Insert Row Below", comment: "")
                : NSLocalizedString("Next Cell", comment: "")
        )
        inputAccessoryView = TableCellAccessoryView(previous: previous, next: next, cancel: cancel, done: done)
    }

    func installDocumentHistory(_ action: @escaping (TableCellField, Bool) -> Bool) {
        onDocumentHistory = action
        let redo = UIBarButtonItem(
            image: UIImage(systemName: "arrow.uturn.forward"),
            primaryAction: UIAction { [weak self] _ in
                guard let self, self.markedTextRange == nil else { return }
                if self.onDocumentHistory?(self, true) != true { self.undoManager?.redo() }
            }
        )
        redo.accessibilityIdentifier = "table-cell.redo"
        redo.accessibilityLabel = NSLocalizedString("Redo", comment: "")
        redoItem = redo
        (inputAccessoryView as? TableCellAccessoryView)?.redoItem = redo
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

    /// Opening another document resigns the field from inside UIKit's focus
    /// update. Leaving the hierarchy at that moment fails an assertion and ends
    /// the app, so disappear now and detach once the update has finished.
    func dismiss() {
        guard isEndingEditing else { removeFromSuperview(); return }
        releaseActions()
        isHidden = true
        readingMask.isHidden = true
        DispatchQueue.main.async { self.removeFromSuperview() }
    }

    override func removeFromSuperview() {
        releaseActions()
        readingMask.removeFromSuperview()
        super.removeFromSuperview()
    }

    /// Resigning first responder can synchronously send didEndEditing.
    /// Dismissed buttons and key commands must also lose their target.
    private func releaseActions() {
        onCommit = nil
        onNavigate = nil
        onCancel = nil
        onDocumentHistory = nil
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        inputAccessoryView?.tintColor = tintColor
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        !text.isEmpty || !revealConcealedDeletion(range)
    }

    private func revealAdjacentDelimiter(forward: Bool) -> Bool {
        guard selectedRange.length == 0, selectedRange.location != NSNotFound else { return false }
        let index = selectedRange.location - (forward ? 0 : 1)
        guard index >= 0, index < textStorage.length else { return false }
        return revealConcealedDeletion((textStorage.string as NSString).rangeOfComposedCharacterSequence(at: index))
    }

    private func revealConcealedDeletion(_ range: NSRange) -> Bool {
        guard selectedRange.length == 0, markedTextRange == nil, !isSettingMarkedText, range.length > 0,
              undoManager?.isUndoing != true, undoManager?.isRedoing != true else { return false }
        refreshDraftAppearance()
        guard MarkdownTableDraftStyler.deletionTouchesConcealedMarkup(range, in: textStorage, at: selectedRange) else {
            return false
        }
        selectedRange = range
        refreshDraftAppearance()
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        if let redoItem, let context {
            redoItem.isEnabled = text.isLiterallyEqual(to: context.displayText) || undoManager?.canRedo == true
        }
        revealCaretAfterEdit = true
        scheduleDraftUpdate()
        setNeedsLayout()
    }

    func textViewDidChangeSelection(_ textView: UITextView) { scheduleDraftUpdate() }
    func textViewDidEndEditing(_ textView: UITextView) {
        isEndingEditing = true
        defer { isEndingEditing = false }
        onCommit?(self, .editingEnded)
    }
}

/// Native toolbar buttons can extend beyond a 44pt toolbar on current iOS.
/// Give them room above the screen edge when a hardware keyboard is connected.
private final class TableCellAccessoryView: UIView {
    private let toolbar = UIToolbar()
    private let space = UIBarButtonItem(systemItem: .flexibleSpace)
    private let previous: UIBarButtonItem
    private let nextButton: UIBarButtonItem
    private let cancel: UIBarButtonItem
    private let done: UIBarButtonItem
    var redoItem: UIBarButtonItem? { didSet { placeActions() } }

    init(previous: UIBarButtonItem, next: UIBarButtonItem, cancel: UIBarButtonItem, done: UIBarButtonItem) {
        self.previous = previous
        self.nextButton = next
        self.cancel = cancel
        self.done = done
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 64))
        autoresizingMask = .flexibleWidth
        placeActions()
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (
            view: TableCellAccessoryView,
            _: UITraitCollection
        ) in
            view.placeActions()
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
    private func placeActions() {
        // On iPad the accessory spans both panes. Keep the actions together
        // on the document side when the Files sidebar is visible.
        var navigation = [previous, nextButton]
        if let redoItem { navigation.append(redoItem) }
        toolbar.items = traitCollection.horizontalSizeClass == .regular
            ? [space] + navigation + [cancel, done]
            : navigation + [space, cancel, done]
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 64) }
}
