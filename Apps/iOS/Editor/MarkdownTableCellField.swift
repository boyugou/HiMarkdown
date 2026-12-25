import EditorKit
import MarkdownCore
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
    /// Undo and Redo go on in the document where the cell has no typing left to take back.
    var onDocumentHistory: ((TableCellField, Bool) -> Bool)?
    private(set) lazy var controls = TableCellControls(field: self)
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
    private(set) lazy var typingHelpCoordinator = MarkdownTypingHelpCoordinator(textView: self) { [weak self] in
        guard let self else { return .none }
        let caret = min(selectedRange.location, textStorage.length)
        return MarkdownProseContext.isProse(after: (textStorage.string as NSString).substring(to: caret))
            ? .prose(correctsSpelling: EditorPreferenceStore.correctsSpelling)
            : .none
    }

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

    /// The system keeps Escape for its word suggestions and does not report the press. Only a
    /// command that comes before them gets it. While a word is composed, Escape belongs to the
    /// input method.
    override var keyCommands: [UIKeyCommand]? {
        guard markedTextRange == nil else { return nil }
        let cancel = UIKeyCommand(
            input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancelWithEscape)
        )
        cancel.wantsPriorityOverSystemBehavior = true
        return [cancel]
    }

    @objc private func cancelWithEscape() { onCancel?() }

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
        zzLog("cell key \(key.rawValue) flags \(modifiers.rawValue) marked \(markedTextRange != nil) text \(text ?? "")")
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
        typingHelp = .none
        // Cell input is plain Markdown text; smart substitutions would change
        // literal quotes and delimiters before the source edit is applied.
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
        controls.install()
    }

    // MARK: - Commands

    var isUnchanged: Bool { context.map { text.isLiterallyEqual(to: $0.displayText) } ?? true }

    func goThroughHistory(redo: Bool) {
        guard markedTextRange == nil, onDocumentHistory?(self, redo) != true else { return }
        if redo { undoManager?.redo() } else { undoManager?.undo() }
    }

    var inlineStyles: Set<EditingAction> {
        guard let parser = draftRenderer?.parser, markedTextRange == nil else { return [] }
        return EditingState.styles(
            at: selectedRange.location,
            in: parser.parseAllInlineSpans(text)
        )
    }

    /// A cell holds the inline styles only. Everything else would break its row.
    func toggle(_ action: EditingAction) {
        if markedTextRange != nil { unmarkText() }
        let edit: MarkdownInlineEdit? = if action == .underline {
            MarkdownUnderlineEditor.edit(text: text, selectedRange: selectedRange)
        } else if let style = action.inlineStyle {
            MarkdownInlineEditor.edit(text: text, selectedRange: selectedRange, style: style)
        } else {
            nil
        }
        guard let edit,
              let start = position(from: beginningOfDocument, offset: edit.replacementRange.location),
              let end = position(from: start, offset: edit.replacementRange.length),
              let range = textRange(from: start, to: end) else { return }
        replace(range, withText: edit.replacementString)
        selectedRange = edit.selectedRangeAfterEdit
    }

    override func toggleBoldface(_ sender: Any?) { toggle(.bold) }
    override func toggleItalics(_ sender: Any?) { toggle(.italic) }
    override func toggleUnderline(_ sender: Any?) { toggle(.underline) }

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
        controls.tintColorDidChange()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if markedTextRange == nil, undoManager?.isUndoing != true, undoManager?.isRedoing != true,
           let selection = selectedTextRange, let typed = MarkdownTypingHelp.replacement(
               for: text, in: range, of: textStorage.string as NSString, isProse: typingHelp != .none,
               curlsApostrophes: false
           ) {
            replace(selection, withText: typed)
            return false
        }
        return !text.isEmpty || !revealConcealedDeletion(range)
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
        controls.refresh()
        revealCaretAfterEdit = true
        scheduleDraftUpdate()
        typingHelpCoordinator.caretDidMove()
        setNeedsLayout()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        controls.refresh()
        scheduleDraftUpdate()
        typingHelpCoordinator.caretDidMove()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        isEndingEditing = true
        defer { isEndingEditing = false }
        onCommit?(self, .editingEnded)
    }
}
