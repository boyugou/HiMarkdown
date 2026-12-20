import AppKit

extension MarkdownTextView {
    /// Tab past the grid commits the draft and inserts the next row together.
    /// The native field remains editable until AppKit accepts the source change.
    func appendTableRowAndEdit(from field: MarkdownTableCellField, context: TableCellEditContext) {
        guard let container = markdownContainer, !container.isSavingTableCell, !field.didCommit else { return }
        let version = container.textVersion
        let draft = field.acceptEditingText(in: field.currentEditor() as? NSTextView)
        let carrier = context.carrierLocation
        guard activeTableCellField === field, container.textVersion == version, !field.didCommit,
              let edit = editRenderedTable(
                  at: carrier,
                  quotedSourceRange: context.quotedSourceRange,
                  using: { text, caret in
                      MarkdownTableEditor.appendRowSavingCellEdit(
                          text: text, selectedRange: caret, row: context.sourceRow, column: context.column,
                          draft: draft, syntaxOptions: container.syntaxOptions
                      )
                  }
              ) else { return }

        let before = documentCaretBeforeTable(carrierLocation: carrier)
        let after = tableDocumentSelection(at: before.location, after: edit)
        let newRow = context.displayRowCount
        let scroll = enclosingScrollView
        let origin = scroll?.contentView.bounds.origin
        container.withStructuredEdit {
            let manager = undoManager
            manager?.beginUndoGrouping()
            defer { manager?.endUndoGrouping() }

            container.isSavingTableCell = true
            container.applyStructuredReplacements(
                [(range: edit.replacementRange, replacement: edit.replacementString)],
                selectedRangeAfterEdit: after, recordsSelectionUndo: false
            )
            container.isSavingTableCell = false
            guard container.textVersion != version else { return }

            container.registerStructuredSelectionUndo(
                from: MarkdownStructuredUndoSelection(
                    ranges: [NSValue(range: before)], tableCell: (carrier, context.displayRow, context.column)
                ),
                to: MarkdownStructuredUndoSelection(
                    ranges: [NSValue(range: after)], tableCell: (carrier, newRow, 0)
                )
            )
            manager?.setActionName(L("Insert Row"))
            dismissTableCellEditor(commit: false)
            container.applyMarkdownRendering(preservingSelection: true)
            if let scroll, let origin {
                scroll.contentView.scroll(to: origin)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            moveCellEditor(
                toDisplayRow: newRow,
                displayColumn: 0,
                carrierLocation: carrier,
                caretAtStart: true,
                restoresDocumentHistory: true
            )
        }
    }
}
