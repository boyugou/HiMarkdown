import UIKit
import EditorKit
import MarkdownCore
import MarkdownRender

extension MarkdownEditorController {
    struct TableUndoSelection {
        let location: Int
        var cell: TableCellContext? = nil
    }

    /// Explicit Done and hardware Return resolve the live grid to a document
    /// insertion point. Focus loss and document closing only save the cell.
    func finishTableCell(_ context: TableCellContext, cellEdit: MarkdownBlockEdit?, keepsKeyboard: Bool) -> Bool {
        let source = textView.textStorage.string as NSString
        let terminalParagraph = MarkdownTableEditor.paragraphAfterTerminalTable(in: source, tableRange: context.tableRange)
        let edit: MarkdownBlockEdit?
        let before: TableUndoSelection
        let destination: Int
        if terminalParagraph == nil,
           let caret = editableCaretBesideTable(context.tableRange, forward: true) {
            edit = cellEdit
            destination = cellEdit.map { offsetAfterTableEdit(caret, edit: $0, movesAtInsertion: true) } ?? caret
            // Undo keeps the caret in that same content with its original offset.
            before = TableUndoSelection(location: caret)
        } else {
            guard let paragraph = terminalParagraph
                ?? MarkdownTableEditor.paragraphAfterTableBeforeFollowingBlock(in: source, tableRange: context.tableRange),
                  let completion = MarkdownTableEditor.finishTableEdit(in: source, cell: cellEdit, paragraph: paragraph) else { return false }
            edit = cellEdit == nil && paragraph.replacementString.isEmpty ? nil : completion
            destination = completion.selectedRangeAfterEdit.location
            let safeCaret = editableCaretBesideTable(context.tableRange, forward: false)
                ?? (paragraph.replacementString.isEmpty ? paragraph.selectedRangeAfterEdit.location : nil)
            before = safeCaret.map { TableUndoSelection(location: $0) }
                ?? TableUndoSelection(location: NSMaxRange(context.tableRange), cell: context)
        }

        if keepsKeyboard { textView.becomeFirstResponder() }
        if let edit {
            performTableCompletion(range: edit.replacementRange, replacement: edit.replacementString,
                                   from: before, to: TableUndoSelection(location: destination), manager: textView.undoManager,
                                   revealSelection: keepsKeyboard)
        } else {
            let selection = NSRange(location: destination, length: 0)
            textView.selectedRange = selection
            if keepsKeyboard { textView.scrollRangeToVisible(selection) }
        }
        if cellEdit != nil { Haptics.created() }
        return true
    }

    /// Own the inverse and its caret together. UITextView's default inverse
    /// selects the replaced range after its Undo notification has already fired.
    private func performTableCompletion(range: NSRange, replacement: String,
                                        from before: TableUndoSelection, to after: TableUndoSelection, manager: UndoManager?,
                                        revealSelection: Bool = true) {
        let source = textView.textStorage.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: source.length) else { return }
        let previous = source.substring(with: range)
        let restoredRange = NSRange(location: range.location, length: replacement.utf16.count)
        let selection = NSRange(location: after.location, length: 0)
        let hadFocus = textView.isFirstResponder
        let revision = parseCache.characterRevision
        let epoch = tableUndoEpoch
        // Avoid UIKit registering a second inverse for the same replacement.
        manager?.disableUndoRegistration()
        apply(replacementRange: range, replacementString: replacement, selectedAfter: selection)
        if !hadFocus, textView.isFirstResponder { textView.resignFirstResponder() }
        manager?.enableUndoRegistration()

        guard tableUndoEpoch == epoch, parseCache.characterRevision != revision else { return }
        manager?.registerUndo(withTarget: self) { [weak manager] controller in
            guard controller.tableUndoEpoch == epoch else { return }
            controller.performTableCompletion(range: restoredRange, replacement: previous, from: after, to: before, manager: manager)
        }
        restoredTableCell = after.cell.map { ($0, parseCache.characterRevision) }
        if textView.isFirstResponder { reopenRestoredTableCell() }
        if revealSelection, activeCellField == nil { textView.scrollRangeToVisible(selection) }
    }

    private func editableCaretBesideTable(_ table: NSRange, forward: Bool) -> Int? {
        guard hasCurrentRenderedSource, let index = parseCache.renderIndex else { return nil }
        return MarkdownTableEditor.writingCaret(beside: table, forward: forward, in: textView.textStorage,
                                                orderedBlocks: index.blocks, blockIndex: index.blockIndex)
    }

    /// A touch Undo can run with the keyboard hidden. Leave a collapsed
    /// selection and restore the cell only when editing resumes at that anchor.
    func reopenRestoredTableCell() {
        guard textView.isFirstResponder, let restored = restoredTableCell else { return }
        restoredTableCell = nil
        let cell = restored.context
        guard activeCellField == nil, parseCache.characterRevision == restored.revision,
              textView.selectedRange == NSRange(location: NSMaxRange(cell.tableRange), length: 0),
              let context = tableCellContext(carrierLocation: cell.carrierLocation, displayRow: cell.displayRow, displayColumn: cell.displayColumn),
              context.displayText.isLiterallyEqual(to: cell.displayText) else { return }
        reopenCellEditor(carrierLocation: cell.carrierLocation, displayRow: cell.displayRow, displayColumn: cell.displayColumn)
        activeCellField?.installDocumentHistory { [weak self] field, redo in
            self?.performTableDocumentHistory(from: field, redo: redo) == true
        }
    }

    private func performTableDocumentHistory(from field: TableCellField, redo: Bool) -> Bool {
        guard field === activeCellField, field.markedTextRange == nil,
              let context = field.context, field.text.isLiterallyEqual(to: context.displayText),
              let manager = textView.undoManager, redo ? manager.canRedo : manager.canUndo else { return false }
        if let local = field.undoManager, local !== manager, redo ? local.canRedo : local.canUndo { return false }
        cancelActiveCellEditor()
        textView.becomeFirstResponder()
        if redo { manager.redo() } else { manager.undo() }
        return true
    }
}
