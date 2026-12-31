import AppKit

extension NSWindow {
    /// A caret parked beside a rendered grid belongs to the surrounding
    /// document. Only a real field or visible pipe source owns the shortcut.
    func insertRowBelowInFocusedTable() -> Bool {
        if let editor = firstResponder as? MarkdownTableNativeFieldEditor {
            guard let field = editor.owningCell, !editor.hasMarkedText() else { return false }
            field.insertRowBelow(in: editor)
            return true
        }
        guard let view = firstResponder as? MarkdownTextView, let container = view.markdownContainer,
              container.sourceCodeMode || view.frozenTableBlock(containing: view.selectedRange().location) == nil
        else { return false }
        return container.applyTableNewRowEdit()
    }
}

extension MarkdownTextView {
    /// Tab past the grid and Insert Row Below commit the draft and row together.
    /// The native field remains editable until AppKit accepts the source change.
    func insertTableRowBelowAndEdit(from field: MarkdownTableCellField, context: TableCellEditContext) {
        guard isEditable, let container = markdownContainer, !container.isSavingTableCell,
              !field.didCommit else { return }
        let version = container.textVersion
        let draft = field.acceptEditingText(in: field.currentEditor() as? NSTextView)
        let carrier = context.carrierLocation
        guard activeTableCellField === field, container.textVersion == version, !field.didCommit,
              let edit = editRenderedTable(
                  at: carrier,
                  quotedSourceRange: context.quotedSourceRange,
                  using: { text, caret in
                      MarkdownTableEditor.insertRowBelowCellEdit(
                          text: text, selectedRange: caret, row: context.sourceRow, column: context.column,
                          draft: draft, syntaxOptions: container.syntaxOptions
                      )
                  }
              ) else { return }

        let before = documentCaretBeforeTable(carrierLocation: carrier)
        let after = tableDocumentSelection(at: before.location, after: edit)
        let newRow = context.displayRow + 1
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
