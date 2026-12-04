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
    func finishTerminalTable(_ context: TableCellContext, cellEdit: MarkdownBlockEdit?, keepsKeyboard: Bool) -> Bool {
        let source = textView.textStorage.string as NSString
        guard let paragraph = MarkdownTableEditor.paragraphAfterTerminalTable(in: source, tableRange: context.tableRange),
              let edit = MarkdownTableEditor.finishTerminalTableEdit(in: source, cell: cellEdit, paragraph: paragraph) else { return false }

        if keepsKeyboard { textView.becomeFirstResponder() }
        let after = TableUndoSelection(location: edit.selectedRangeAfterEdit.location)
        if edit.replacementRange.length == 0, edit.replacementString.isEmpty {
            textView.selectedRange = edit.selectedRangeAfterEdit
        } else {
            let safeCaret = editableCaretBeforeTable(context.tableRange) ?? (paragraph.replacementString.isEmpty ? source.length : nil)
            let before = safeCaret.map { TableUndoSelection(location: $0) }
                ?? TableUndoSelection(location: NSMaxRange(context.tableRange), cell: context)
            performTableCompletion(range: edit.replacementRange, replacement: edit.replacementString,
                                   from: before, to: after, manager: textView.undoManager)
        }
        if cellEdit != nil { Haptics.created() }
        return true
    }

    /// Own the inverse and its caret together. UITextView's default inverse
    /// selects the replaced range after its Undo notification has already fired.
    private func performTableCompletion(range: NSRange, replacement: String,
                                        from before: TableUndoSelection, to after: TableUndoSelection, manager: UndoManager?) {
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
        if activeCellField == nil { textView.scrollRangeToVisible(selection) }
    }

    /// Use real parsed content before the table for Undo. A hidden delimiter
    /// such as a code fence or setext underline is never an insertion point.
    private func editableCaretBeforeTable(_ table: NSRange) -> Int? {
        guard hasCurrentRenderedSource, let index = parseCache.renderIndex, table.location > 0 else { return nil }
        let preceding = NSRange(location: 0, length: table.location)
        let storage = textView.textStorage
        for candidate in index.blockIndex.candidateIndices(touching: preceding).reversed() {
            let block = index.blocks[candidate]
            guard NSMaxRange(block.sourceRange) <= table.location,
                  NSLocationInRange(block.sourceRange.location, preceding), block.contentRange.length > 0,
                  storage.attribute(.hiMarkdownRenderedTable, at: block.sourceRange.location, effectiveRange: nil) == nil else { continue }
            switch block.kind {
            case .paragraph, .heading, .quote, .unorderedListItem, .orderedListItem, .taskListItem, .indentedCodeBlock:
                return NSMaxRange(block.contentRange)
            case .fencedCodeBlock(let language) where language?.lowercased() != "mermaid" && language?.lowercased() != "math":
                return NSMaxRange(block.contentRange)
            default:
                continue
            }
        }
        return nil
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
