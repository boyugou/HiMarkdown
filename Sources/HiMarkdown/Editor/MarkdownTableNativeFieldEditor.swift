import AppKit
import MarkdownRender

final class MarkdownTableNativeFieldEditor: NSTextView {
    weak var owningCell: MarkdownTableCellField?
    private let typingUndoManager = UndoManager()
    override var undoManager: UndoManager? { typingUndoManager }
    let draftStyler = MarkdownTableDraftStyler()
    private var draftUpdateScheduled = false
    private var isSettingMarkedText = false

    // A short cell may clamp the visible caret. Keep the original column for
    // successive arrow moves until the user repositions the caret or types.
    private var verticalAnchor: (column: CGFloat, selection: NSRange, affinity: NSSelectionAffinity)?

    var preferredVerticalColumn: CGFloat? {
        guard let anchor = verticalAnchor, anchor.selection == selectedRange(),
              anchor.affinity == selectionAffinity else { return nil }
        return anchor.column
    }

    func rememberVerticalColumn(_ column: CGFloat) {
        verticalAnchor = (column, selectedRange(), selectionAffinity)
    }

    func forgetVerticalColumn() {
        verticalAnchor = nil
    }

    override func mouseDown(with event: NSEvent) {
        forgetVerticalColumn()
        super.mouseDown(with: event)
    }

    /// The document moves its page only for the text that is being edited.
    override func scrollToVisible(_ rect: NSRect) -> Bool {
        let host = owningCell?.superview as? MarkdownTextView
        host?.requestedScrollDepth += 1
        defer { host?.requestedScrollDepth -= 1 }
        return super.scrollToVisible(rect)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        owningCell?.appendTableContextMenuItems(to: menu)
        return menu
    }

    override func doCommand(by selector: Selector) {
        guard selector == #selector(moveUp(_:)) || selector == #selector(moveDown(_:)),
              !hasMarkedText(), selectedRange().length == 0,
              let owningCell, let column = owningCell.insertionColumn(in: self) else {
            forgetVerticalColumn()
            super.doCommand(by: selector)
            return
        }
        let before = selectedRange()
        let oldAffinity = selectionAffinity
        super.doCommand(by: selector)
        if owningCell.currentEditor() === self, selectedRange().length == 0,
           selectedRange() != before || selectionAffinity != oldAffinity {
            owningCell.keepVerticalColumn(column, in: self)
        }
    }

    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if replacementString?.isEmpty == true, !hasMarkedText(), !isSettingMarkedText, let textStorage,
           undoManager?.isUndoing != true, undoManager?.isRedoing != true {
            refreshDraftAppearance()
            if MarkdownTableDraftStyler.deletionTouchesConcealedMarkup(
                affectedCharRange,
                in: textStorage,
                at: selectedRange()
            ) {
                setSelectedRange(affectedCharRange)
                refreshDraftAppearance()
                return false
            }
        }
        return super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting { scheduleDraftUpdate() }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        isSettingMarkedText = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        isSettingMarkedText = false
        revealDraftInsertionLine()
        scheduleDraftUpdate()
    }

    override func unmarkText() {
        super.unmarkText()
        draftStyler.invalidate()
        scheduleDraftUpdate()
    }

    override func didChangeText() {
        forgetVerticalColumn()
        super.didChangeText()
        if !isSettingMarkedText { revealDraftInsertionLine() }
        scheduleDraftUpdate()
    }

    private func revealDraftInsertionLine() {
        guard let field = owningCell, field.currentEditor() === self, !field.didCommit,
              window?.firstResponder === self, let host = field.superview as? MarkdownTextView else { return }
        field.revealInsertionLine(in: host)
    }

    func refreshDraftAppearance() {
        guard !hasMarkedText(), !isSettingMarkedText else { return }
        owningCell?.refreshDraftAppearance(in: self)
    }

    func scheduleDraftUpdate() {
        guard !draftUpdateScheduled else { return }
        draftUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            draftUpdateScheduled = false
            refreshDraftAppearance()
        }
    }

    // The window handles undo: by default and uses its document undo manager.
    // A cell draft has a separate history until it commits. Handle both menu
    // actions here, including when that history is empty.
    @objc(undo:) func undoDraft(_ sender: Any?) {
        if typingUndoManager.canUndo { typingUndoManager.undo() }
        else { owningCell?.performDocumentHistory(redo: false) }
    }

    @objc(redo:) func redoDraft(_ sender: Any?) {
        if typingUndoManager.canRedo { typingUndoManager.redo() }
        else { owningCell?.performDocumentHistory(redo: true) }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoDraft(_:)): return typingUndoManager.canUndo || owningCell?.documentHistoryWhenClean?
            .canUndo == true
        case #selector(redoDraft(_:)): return typingUndoManager.canRedo || owningCell?.documentHistoryWhenClean?
            .canRedo == true
        default: return super.validateMenuItem(menuItem)
        }
    }

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard let plain = board.string(forType: .string) ?? MarkdownClipboardCommands.tabularText(from: board) else {
            super.paste(sender)
            return
        }
        insertText(MarkdownTablePaste.sanitizeForSingleCell(plain), replacementRange: selectedRange())
    }
}
