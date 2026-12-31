import AppKit
import MarkdownCore
import MarkdownRender

/// The editable field overlaid on a rendered table cell. It carries its own
/// edit target so the text view needs no per-instance stored state, and acts as
/// its own delegate to commit on Return/Tab and cancel on Escape.
final class MarkdownTableCellField: NSTextField, NSTextFieldDelegate {
    private weak var host: MarkdownTextView?
    private(set) var editContext: TableCellEditContext?
    /// One-shot commit latch; `invalidateForForeignEdit` (colocated
    /// foreign-edit seam) disarms it when stale coordinates must not commit.
    var didCommit = false
    var restoresDocumentHistory = false
    private(set) var hasPendingChanges = false

    // The field paints over both grid strokes, but their shared edge belongs
    // to the grid's hit test. An active cell must not steal its neighbor's
    // first pixel. AppKit passes hit-test points in the superview's coordinates.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let context = editContext else { return super.hitTest(point) }
        let border = MarkdownTableGridLayout.defaultBorder * context.cellScale
        guard frame.insetBy(dx: border, dy: border).contains(point) else { return nil }
        return super.hitTest(point)
    }

    func appendTableContextMenuItems(to menu: NSMenu) {
        guard let host, host.activeTableCellField === self, let editContext else { return }
        host.appendTableMenuItems(to: menu, for: editContext)
    }

    func reportPendingChanges(_ pending: Bool) {
        guard hasPendingChanges != pending else { return }
        hasPendingChanges = pending
        NotificationCenter.default.post(name: .hiMarkdownTableCellDirtyStateChanged, object: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        // AppKit's cell draws inside the text inset. Cover the full overlay so
        // a rewrapped grid cannot show slivers of the saved text beside a draft.
        if let backgroundColor {
            backgroundColor.setFill()
            NSBezierPath(rect: bounds.intersection(dirtyRect)).fill()
        }
        super.draw(dirtyRect)
        guard let context = editContext, let palette = host?.markdownContainer?.renderSettings.palette else { return }
        let border = max(1, MarkdownTableGridLayout.defaultBorder * context.cellScale)
        let outline = NSBezierPath(rect: bounds.insetBy(dx: border / 2, dy: border / 2))
        outline.lineWidth = border
        palette.color(.accent).setStroke()
        outline.stroke()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard let host, let editContext else { return }
        backgroundColor = host.tableCellFieldBackground(for: editContext)
    }

    func configure(host: MarkdownTextView, context: TableCellEditContext) {
        self.host = host
        self.editContext = context
        let padded = MarkdownTableCellFieldCell(textCell: context.initialText)
        cell = padded
        stringValue = context.initialText
        delegate = self
        updateGridTextInset(for: context, cell: padded)
        applyGridAppearance(host: host, context: context, cell: padded)
    }

    func updateLayout(_ context: TableCellEditContext, editor: NSTextView, refreshAppearance: Bool) {
        guard let host, let padded = cell as? MarkdownTableCellFieldCell else { return }
        let old = editContext
        editContext = context
        let contentGeometryChanged = old?.cellFrame.size != context.cellFrame.size
            || old?.cellScale != context.cellScale || old?.horizontalPadding != context.horizontalPadding
        guard refreshAppearance || contentGeometryChanged || old?.cellFrame.origin != context.cellFrame.origin
        else { return }
        updateGridTextInset(for: context, cell: padded)
        frame = context.cellFrame
        if refreshAppearance || old?.cellScale != context.cellScale {
            refreshGridEditorAppearance(editor, host: host, context: context, cell: padded)
        }
        alignEditorContent(editor)
        if contentGeometryChanged {
            revealInsertionLineAfterReflow(in: editor)
        }
    }

    func refreshDraftAppearance(in editor: MarkdownTableNativeFieldEditor) {
        guard currentEditor() === editor, let context = editContext, let storage = editor.textStorage,
              let renderer = host?.markdownContainer?.renderer else { return }
        let changed = editor.draftStyler.update(
            storage, renderer: renderer, selection: editor.selectedRange(), isHeader: context.isHeader,
            scale: context.cellScale, alignment: alignment, undoManager: editor.undoManager
        )
        let typing = MarkdownTableDraftStyler.typingAttributes(
            editor.typingAttributes,
            in: storage,
            at: editor.selectedRange(),
            font: font,
            color: textColor
        )
        if !NSDictionary(dictionary: typing)
            .isEqual(NSDictionary(dictionary: editor.typingAttributes)) { editor.typingAttributes = typing }
        if changed {
            alignEditorContent(editor)
            revealInsertionLineAfterReflow(in: editor)
        }
    }

    /// Replaces the field editor's default focus selection (which selects the
    /// whole cell text) with a zero-length caret. With `focusPoint` (a click in
    /// `view`'s coordinates) the caret lands at the nearest insertion point to the
    /// click; otherwise it goes to the text end, or the start when `caretAtStart`
    /// (Right into the next cell starts at its first insertion point). Must run
    /// after `makeFirstResponder`, once the editor exists.
    func placeCaret(
        forFocusPoint focusPoint: NSPoint?,
        in view: NSView,
        editingOffset: Int? = nil,
        clickCount: Int = 1,
        caretAtStart: Bool = false
    ) {
        guard let editor = currentEditor() as? NSTextView else { return }
        (editor as? MarkdownTableNativeFieldEditor)?.forgetVerticalColumn()
        let end = (editor.string as NSString).length
        var caret = caretAtStart ? 0 : end
        if let editingOffset {
            caret = min(editingOffset, end)
        } else if let focusPoint {
            let pointInEditor = editor.convert(focusPoint, from: view)
            caret = min(editor.characterIndexForInsertion(at: pointInEditor), end)
        }
        editor.setSelectedRange(NSRange(location: caret, length: 0))
        if clickCount == 2 { editor.selectWord(nil) }
        if clickCount >= 3 { editor.selectParagraph(nil) }
        (editor as? MarkdownTableNativeFieldEditor)?.refreshDraftAppearance()
        if editingOffset != nil, clickCount == 1 { revealInsertionLineAfterReflow(in: editor) }
    }

    /// Format the live field, keeping its draft private until the cell is saved.
    /// An explicit format action accepts visible IME text before editing its range,
    /// just as a document-level structured edit does.
    func applyInlineEdit(_ makeEdit: (String, NSRange) -> MarkdownInlineEdit?) {
        guard let editor = currentEditor() as? NSTextView else { return }
        let draft = acceptEditingText(in: editor)
        guard let edit = makeEdit(draft, editor.selectedRange()),
              editor.shouldChangeText(in: edit.replacementRange, replacementString: edit.replacementString)
        else { return }
        editor.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        editor.didChangeText()
        editor.setSelectedRange(edit.selectedRangeAfterEdit)
    }

    func insertRowBelow(in editor: MarkdownTableNativeFieldEditor) {
        guard let host, let editContext, host.activeTableCellField === self, currentEditor() === editor,
              editor.isEditable, !editor.hasMarkedText() else { return }
        host.insertTableRowBelowAndEdit(from: self, context: editContext)
    }

    func commitEdit(
        documentCaret: Int? = nil,
        paragraphAfterTable: MarkdownBlockEdit? = nil,
        materializesEmptyCell: Bool = false
    ) {
        guard !didCommit, let editContext, let host else { return }
        didCommit = true
        let version = host.markdownContainer?.textVersion
        let draft = acceptEditingText(in: currentEditor() as? NSTextView)
        guard host.activeTableCellField === self, host.markdownContainer?.textVersion == version,
              paragraphAfterTable != nil || materializesEmptyCell || !draft
                  .isLiterallyEqual(to: editContext.initialText) else { return }
        if let paragraphAfterTable {
            host.commitTableCellAndParagraph(editContext, draft: draft, paragraph: paragraphAfterTable)
            return
        }
        host.applyTableCellEdit(
            carrierLocation: editContext.carrierLocation,
            sourceRow: editContext.sourceRow,
            column: editContext.column,
            newText: draft,
            quotedSourceRange: editContext.quotedSourceRange,
            documentCaret: documentCaret,
            materializesEmptyCell: materializesEmptyCell
        )
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            // Return commits and closes (predictable "done"); Tab moves on.
            host?.finishTableCellKeyboardEditing(commit: true, towardFollowingText: true)
            return true
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        case #selector(NSResponder.insertTab(_:)):
            host?.navigateTableCellEditor(.forward)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            host?.navigateTableCellEditor(.backward)
            return true
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)):
            let forward = commandSelector == #selector(NSResponder.moveDown(_:))
            guard !canMoveVerticallyWithinCell(textView, forward: forward) else { return false }
            host?.navigateTableCellEditorToRow(TableCellVerticalArrival(
                column: insertionColumn(in: textView),
                forward: forward
            ))
            return true
        case #selector(NSResponder.moveLeft(_:)), #selector(NSResponder.moveRight(_:)):
            // At the edge of the cell's text, the key moves to the cell on that side. Otherwise
            // the field editor moves the caret within the text.
            let movesRight = commandSelector == #selector(NSResponder.moveRight(_:))
            let textStartsAtRight = MarkdownWritingDirection.startsAtRight(textView.string)
            let edge = movesRight == textStartsAtRight ? 0 : textView.string.utf16.count
            guard let editContext, textView.selectedRange() == NSRange(location: edge, length: 0)
            else { return false }
            let forward = movesRight != editContext.tableStartsAtRight
            host?.navigateTableCellEditor(forward ? .forward : .backward, isArrowKey: true, caretAtStart: forward)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            host?.finishTableCellKeyboardEditing(commit: false, towardFollowingText: true)
            return true
        default:
            return false
        }
    }

    /// Commit when the field editor truly ends editing (click-away, window
    /// resign). Unlike overriding `resignFirstResponder`, this is NOT raised by
    /// the internal `becomeFirstResponder` → field-editor handoff that fires the
    /// instant the field opens, so it no longer dismisses the editor before the
    /// user can type. Guarded so it only acts on the active, not-yet-committed
    /// field.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard host?.activeTableCellField === self, !didCommit else { return }
        host?.dismissTableCellEditor(commit: true)
    }
}

/// An `NSTextFieldCell` that insets its text by `textInset` on every axis, so
/// the in-place cell editor's text sits where the grid drew the cell's content
/// (the grid pads each cell by `cellPadX`/`cellPadY`, scaled to the drawn size).
/// Without the inset the borderless field's text hugs the cell's left edge and
/// the glyphs jump left/up the instant the editor opens.
final class MarkdownTableCellFieldCell: NSTextFieldCell {
    var textInset: NSSize = .zero

    // AppKit's shared field editor otherwise records keystrokes on the window's
    // document undo manager. Those ranges become invalid when the field closes.
    private lazy var cellEditor: MarkdownTableNativeFieldEditor = {
        // The draft styler needs NSLayoutManager. Migrating on first use
        // can commit the first marked syllable before the IME replaces it.
        let editor = MarkdownTableNativeFieldEditor(usingTextLayoutManager: false)
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.allowsUndo = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        cellEditor.owningCell = controlView as? MarkdownTableCellField
        return cellEditor
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        // The grid's TextKit container has no extra fragment padding; AppKit
        // otherwise adds two points inside the already-inset native editor.
        if let view = editor as? NSTextView {
            view.textContainer?.lineFragmentPadding = 0
            (view as? MarkdownTableNativeFieldEditor)?.draftStyler.invalidate()
            if let host = controlView?.superview as? MarkdownTextView {
                view.insertionPointColor = host.insertionPointColor
                view.selectedTextAttributes = host.selectedTextAttributes
            }
        }
        return editor
    }

    private func contentRect(in bounds: NSRect) -> NSRect {
        guard !bounds.isNull, !bounds.isInfinite else { return .zero }
        // AppKit also asks for editing geometry while a field is being sized.
        // Over-insetting those narrow bounds produces CGRect.null (infinite origin).
        let dx = min(textInset.width, max(0, (bounds.width - 1) / 2))
        let dy = min(textInset.height, max(0, (bounds.height - 1) / 2))
        return bounds.insetBy(dx: dx, dy: dy)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: contentRect(in: rect))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        super.titleRect(forBounds: contentRect(in: rect))
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(withFrame: contentRect(in: rect), in: controlView, editor: editor, delegate: delegate, event: event)
        if let editor = editor as? NSTextView { (controlView as? MarkdownTableCellField)?.alignEditorContent(editor) }
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor: NSText,
        delegate: Any?,
        start: Int,
        length: Int
    ) {
        super.select(
            withFrame: contentRect(in: rect),
            in: controlView,
            editor: editor,
            delegate: delegate,
            start: start,
            length: length
        )
        if let editor = editor as? NSTextView { (controlView as? MarkdownTableCellField)?.alignEditorContent(editor) }
    }
}
