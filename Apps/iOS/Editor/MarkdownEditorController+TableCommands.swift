import EditorKit
import MarkdownRender
import UIKit

extension MarkdownEditorController {
    /// An empty table of three columns and two rows, with the first header cell open.
    func insertTable() {
        if textView.markedTextRange != nil { textView.unmarkText() }
        let selection = textView.selectedRange
        guard allowsFormat(.table), let edit = MarkdownBlockEditor.tableInsertionEdit(
            text: textView.textStorage.string, selectedRange: selection,
            header: ["", "", ""], rows: [["", "", ""]]
        ) else { return }
        let start = edit.selectedRangeAfterEdit.location
        performEdit(
            range: edit.replacementRange, replacement: edit.replacementString,
            from: EditUndoDestination(location: selection.location),
            to: EditUndoDestination(location: start, cell: .init(carrierLocation: start, row: 0, column: 0, text: "")),
            manager: textView.undoManager
        )
    }

    /// Changes the table around the cell being edited. What was typed in the
    /// cell is written first, so that each of the two goes back on its own.
    func perform(_ command: MarkdownTableCommand) {
        guard let field = activeCellField, let context = field.context,
              command == .deleteTable || change(for: command, around: context) != nil else { return }
        commitCellEditor(field) { _ in
            guard let context = tableCellContext(
                carrierLocation: context.carrierLocation,
                displayRow: context.displayRow, displayColumn: context.displayColumn
            ) else { return }
            let source = textView.textStorage.string as NSString
            let end = NSMaxRange(context.tableRange)
            let before = EditUndoDestination(location: end, cell: .init(context))
            let edit: MarkdownBlockEdit
            let after: EditUndoDestination
            if command == .deleteTable {
                edit = MarkdownRenderedBlockDeletion.removing(context.tableRange, in: source)
                after = EditUndoDestination(location: edit.selectedRangeAfterEdit.location)
            } else {
                guard let change = change(for: command, around: context), let cell = change.cell else { return }
                edit = change.edit
                after = EditUndoDestination(
                    location: offsetAfterTableEdit(end, edit: edit, movesAtInsertion: true),
                    cell: .init(
                        carrierLocation: context.carrierLocation, row: cell.row, column: cell.column,
                        text: change.isNewCell ? "" : text(ofCellAfter: command, from: context, to: cell)
                    )
                )
            }
            startNewUndoStep()
            performEdit(
                range: edit.replacementRange, replacement: edit.replacementString,
                from: before, to: after, manager: textView.undoManager, handingOff: field
            )
            // Deleting the table leaves the caret in the document, with the keyboard.
            if activeCellField == nil { textView.becomeFirstResponder() }
        }
        Haptics.created()
    }

    func allows(_ command: MarkdownTableCommand, in context: TableCellContext) -> Bool {
        command == .deleteTable || change(for: command, around: context) != nil
    }

    /// A moved or aligned cell keeps its text. After a deletion, its neighbor's shows.
    private func text(
        ofCellAfter command: MarkdownTableCommand, from context: TableCellContext, to cell: (row: Int, column: Int)
    ) -> String {
        let isDeletion = command == .deleteRow || command == .deleteColumn
        guard isDeletion else { return context.displayText }
        let isLastRow = context.displayRow == context.displayRowCount - 1
        let isLastColumn = context.displayColumn == context.columnCount - 1
        return tableCellContext(
            carrierLocation: context.carrierLocation,
            displayRow: command == .deleteRow && !isLastRow ? cell.row + 1 : cell.row,
            displayColumn: command == .deleteColumn && !isLastColumn ? cell.column + 1 : cell.column
        )?.displayText ?? ""
    }

    private func change(
        for command: MarkdownTableCommand, around context: TableCellContext
    ) -> MarkdownTableCommand.Change? {
        let table = MarkdownTableCommand.Table(
            row: context.displayRow, column: context.displayColumn,
            sourceRow: MarkdownTableEditor.sourceRowIndex(
                forDisplayRow: context.displayRow, isHeaderless: context.isHeaderless
            ),
            rowCount: context.displayRowCount, columnCount: context.columnCount, alignment: context.alignment
        )
        var cell: MarkdownTableCommand.Change?
        let edit = editRenderedTable(context) { source, carrier in
            cell = command.change(in: table, text: source, carrier: carrier)
            return cell?.edit
        }
        guard let edit, let cell else { return nil }
        return MarkdownTableCommand.Change(edit: edit, cell: cell.cell, isNewCell: cell.isNewCell)
    }

    /// The undo manager gathers everything that happens in one pass of the run loop.
    private func startNewUndoStep() {
        guard let manager = textView.undoManager, manager.groupsByEvent, manager.groupingLevel == 1 else { return }
        manager.endUndoGrouping()
        manager.beginUndoGrouping()
    }
}
