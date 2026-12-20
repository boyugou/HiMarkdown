import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

extension MarkdownEditorController {
    struct TableUndoSelection {
        struct Cell {
            let carrierLocation: Int
            let row: Int
            let column: Int
            let text: String

            init(carrierLocation: Int, row: Int, column: Int, text: String) {
                self.carrierLocation = carrierLocation
                self.row = row
                self.column = column
                self.text = text
            }

            init(_ context: TableCellContext) {
                self.init(
                    carrierLocation: context.carrierLocation,
                    row: context.displayRow,
                    column: context.displayColumn,
                    text: context.displayText
                )
            }
        }

        let location: Int
        var cell: Cell? = nil
    }

    func applyTableRowInsertion(_ edit: MarkdownBlockEdit, from field: TableCellField, context: TableCellContext) {
        let originalEnd = NSMaxRange(context.tableRange)
        let before = TableUndoSelection(location: originalEnd, cell: .init(context))
        let appended = TableUndoSelection.Cell(
            carrierLocation: context.carrierLocation,
            row: context.displayRowCount,
            column: 0,
            text: ""
        )
        let destination = offsetAfterTableEdit(originalEnd, edit: edit, movesAtInsertion: true)
        performTableEdit(
            range: edit.replacementRange,
            replacement: edit.replacementString,
            from: before,
            to: TableUndoSelection(location: destination, cell: appended),
            manager: textView.undoManager,
            handingOff: field
        )
    }

    /// Explicit Done and hardware Return resolve the live grid to a document
    /// insertion point. Focus loss and document closing only save the cell.
    func finishTableCell(_ context: TableCellContext, cellEdit: MarkdownBlockEdit?, keepsKeyboard: Bool) -> Bool {
        let source = textView.textStorage.string as NSString
        let terminalParagraph = MarkdownTableEditor.paragraphAfterTerminalTable(
            in: source,
            tableRange: context.tableRange
        )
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
                ?? MarkdownTableEditor.paragraphAfterTableBeforeFollowingBlock(
                    in: source,
                    tableRange: context.tableRange
                ),
                let completion = MarkdownTableEditor
                    .finishTableEdit(in: source, cell: cellEdit, inserting: paragraph) else { return false }
            edit = cellEdit == nil && paragraph.replacementString.isEmpty ? nil : completion
            destination = completion.selectedRangeAfterEdit.location
            let safeCaret = editableCaretBesideTable(context.tableRange, forward: false)
                ?? (paragraph.replacementString.isEmpty ? paragraph.selectedRangeAfterEdit.location : nil)
            before = safeCaret.map { TableUndoSelection(location: $0) }
                ?? TableUndoSelection(location: NSMaxRange(context.tableRange), cell: .init(context))
        }

        if keepsKeyboard { textView.becomeFirstResponder() }
        if let edit {
            performTableEdit(
                range: edit.replacementRange,
                replacement: edit.replacementString,
                from: before,
                to: TableUndoSelection(location: destination),
                manager: textView.undoManager,
                revealSelection: keepsKeyboard
            )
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
    private func performTableEdit(
        range: NSRange,
        replacement: String,
        from before: TableUndoSelection,
        to after: TableUndoSelection,
        manager: UndoManager?,
        revealSelection: Bool = true,
        handingOff field: TableCellField? = nil
    ) {
        let source = textView.textStorage.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: source.length) else { return }
        let previous = source.substring(with: range)
        let restoredRange = NSRange(location: range.location, length: replacement.utf16.count)
        let selection = NSRange(location: after.location, length: 0)
        let hadFocus = textView.isFirstResponder
        let revision = parseCache.characterRevision
        let epoch = tableUndoEpoch
        withSettledSourceEdit {
            // Render the new grid while the old field still owns the keyboard.
            if field != nil { activeCellField = nil }
            manager?.disableUndoRegistration()
            apply(replacementRange: range, replacementString: replacement, selectedAfter: selection)
            manager?.enableUndoRegistration()
            if !hadFocus, textView.isFirstResponder { textView.resignFirstResponder() }
            guard tableUndoEpoch == epoch else {
                field?.removeFromSuperview()
                return
            }
            guard parseCache.characterRevision != revision else {
                activeCellField = field
                return
            }
            manager?.registerUndo(withTarget: self) { [weak manager] controller in
                guard controller.tableUndoEpoch == epoch else { return }
                controller.performTableEdit(
                    range: restoredRange,
                    replacement: previous,
                    from: after,
                    to: before,
                    manager: manager
                )
            }
            restoredTableCell = after.cell.map { _ in (after, parseCache.characterRevision) }
            if hadFocus || field != nil { openPendingTableCell() }
            field?.removeFromSuperview()
            if revealSelection, activeCellField == nil { textView.scrollRangeToVisible(selection) }
        }
    }

    private func editableCaretBesideTable(_ table: NSRange, forward: Bool) -> Int? {
        guard hasCurrentRenderedSource, let index = parseCache.renderIndex else { return nil }
        return MarkdownTableEditor.writingCaret(
            beside: table,
            forward: forward,
            in: textView.textStorage,
            orderedBlocks: index.blocks,
            blockIndex: index.blockIndex
        )
    }

    /// A touch Undo can run with the keyboard hidden. Leave a collapsed
    /// selection and restore the cell only when editing resumes at that anchor.
    func reopenRestoredTableCell() {
        guard textView.isFirstResponder else { return }
        openPendingTableCell()
    }

    private func openPendingTableCell() {
        guard let restored = restoredTableCell else { return }
        restoredTableCell = nil
        guard let cell = restored.selection.cell, activeCellField == nil,
              parseCache.characterRevision == restored.revision,
              textView.selectedRange == NSRange(location: restored.selection.location, length: 0),
              let context = tableCellContext(
                  carrierLocation: cell.carrierLocation,
                  displayRow: cell.row,
                  displayColumn: cell.column
              ),
              context.displayText.isLiterallyEqual(to: cell.text) else { return }
        presentCellEditor(for: context)
        activeCellField?.installDocumentHistory { [weak self] field, redo in
            self?.performTableDocumentHistory(from: field, redo: redo) == true
        }
    }

    private func performTableDocumentHistory(from field: TableCellField, redo: Bool) -> Bool {
        guard field === activeCellField, field.markedTextRange == nil,
              let context = field.context, field.text.isLiterallyEqual(to: context.displayText),
              let manager = textView.undoManager, redo ? manager.canRedo : manager.canUndo else { return false }
        if let local = field.undoManager, local !== manager, redo ? local.canRedo : local.canUndo { return false }
        activeCellField = nil
        textView.becomeFirstResponder()
        if redo { manager.redo() } else { manager.undo() }
        field.removeFromSuperview()
        return true
    }
}
