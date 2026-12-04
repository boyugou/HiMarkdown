import AppKit

final class MarkdownTableNativeFieldEditor: NSTextView {
    weak var owningCell: MarkdownTableCellField?
    private let typingUndoManager = UndoManager()
    override var undoManager: UndoManager? { typingUndoManager }

    // A short cell may clamp the visible caret. Keep the original column for
    // successive arrow moves until the user repositions the caret or types.
    private var verticalAnchor: (column: CGFloat, selection: NSRange, affinity: NSSelectionAffinity)?

    var preferredVerticalColumn: CGFloat? {
        guard let anchor = verticalAnchor, anchor.selection == selectedRange(), anchor.affinity == selectionAffinity else { return nil }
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

    override func didChangeText() {
        forgetVerticalColumn()
        super.didChangeText()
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
        case #selector(undoDraft(_:)): return typingUndoManager.canUndo || owningCell?.documentHistoryWhenClean?.canUndo == true
        case #selector(redoDraft(_:)): return typingUndoManager.canRedo || owningCell?.documentHistoryWhenClean?.canRedo == true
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
