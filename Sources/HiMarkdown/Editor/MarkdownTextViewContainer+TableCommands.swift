import AppKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextViewContainer {
    func applyTableNewRowEdit() -> Bool {
        guard textView.isEditable, !isApplyingStructuredEdit, !textView.hasMarkedText(),
              let range = singleSelectedRange(), range.length == 0 else { return false }
        let source = textView.string as NSString
        guard source.substring(with: source.lineRange(for: range)).contains("|"),
              let edit = sourceTableEdit(at: range, using: {
                  MarkdownTableEditor.insertRowBelowCaretEdit(text: $0, caret: $1.location)
              }) else { return false }
        appendSourceRow(edit, actionName: "Insert Row")
        return true
    }

    func applyTableTabNavigation(isBackward: Bool) -> Bool {
        guard let selectedRange = singleSelectedRange() else { return false }
        let caret = selectedRange.location
        if !sourceCodeMode, selectedRange.length == 0, !textView.hasMarkedText(),
           !textView.hasCurrentRenderedSource, tableSourceInput.editEnd == caret,
           (0...sourceTextStorage.length).contains(caret),
           MarkdownBlockquote.markerRun(
               atLineStart: sourceTextStorage.lineStart(containing: caret), in: textView.string as NSString
           ).depth > 0 {
            applyMarkdownRendering(preservingSelection: true)
        }
        // A rendered grid is one object in the document. Tab enters its
        // native editor, never a hidden pipe offset under the carrier image.
        if !sourceCodeMode, selectedRange.length == 0, !textView.hasMarkedText(),
           textView.frozenTableBlock(containing: selectedRange.location) != nil {
            if !textView.hasCurrentRenderedSource { applyMarkdownRendering(preservingSelection: true) }
            if let table = textView.frozenTableBlock(containing: selectedRange.location) {
                guard textView.isEditable, textView.activeTableCellField == nil,
                      let grid = textView.renderedGrid(in: table),
                      let layout = grid.glyph.tableLayout else { return true }
                textView.moveCellEditor(
                    toDisplayRow: isBackward ? layout.rowCount - 1 : 0,
                    displayColumn: isBackward ? layout.columnCount - 1 : 0,
                    carrierLocation: grid.carrierRange.location,
                    caretAtStart: !isBackward
                )
                return true
            }
        }

        let result: TabNavigationResult?
        if selectedRange.length == 0, textView.hasCurrentRenderedSource,
           let table = textView.tableBlock(
               containing: caret, markedBy: sourceCodeMode ? .hiMarkdownSourceTable : .hiMarkdownLiteralTable
           ),
           MarkdownBlockquote.markerRun(atLineStart: table.location, in: textView.string as NSString).depth > 0 {
            result = MarkdownTableEditor.quotedTabNavigation(
                text: textView.string, tableRange: table, caret: caret, isBackward: isBackward
            )
        } else {
            // A pipe in prose must not turn indentation into an orphan row.
            guard isTableContextAvailable(at: caret) else { return false }
            result = MarkdownTableEditor.tabNavigation(
                text: textView.string, selectedRange: selectedRange, isBackward: isBackward
            )
        }

        switch result {
        case nil: return false
        case .moveCursor(let range):
            textView.setSelectedRange(range)
            return true
        case .insertEdit(let edit):
            appendSourceRow(edit, actionName: "Insert Row")
            return true
        }
    }

    private func appendSourceRow(_ edit: MarkdownBlockEdit, actionName: String? = nil) {
        // Keep the caret inside the visible source row for the entire edit.
        // The insertion ends after the last pipe, the caret in the first cell.
        tableSourceInput.navigationTarget = edit.selectedRangeAfterEdit.location
        defer { tableSourceInput.navigationTarget = nil }
        apply(edit, actionName: actionName)
    }

    @objc func insertTableRowAbove(_ sender: Any? = nil) {
        applyTableEdit("Insert Row Above", sender: sender) { MarkdownTableEditor.insertRowEdit(
            text: $0,
            selectedRange: $1,
            below: false,
            cell: $2
        ) }
    }

    @objc func insertTableRowBelow(_ sender: Any? = nil) {
        if !((sender as? NSMenuItem)?.representedObject is RenderedTableMenuTarget), isCommandTargetWindow,
           let window = textView.window {
            if window.firstResponder is MarkdownTableNativeFieldEditor ||
                (window.firstResponder === textView && textView.selectedRange().length == 0) {
                _ = window.insertRowBelowInFocusedTable()
                return
            }
        }
        applyTableEdit("Insert Row Below", sender: sender) { MarkdownTableEditor.insertRowEdit(
            text: $0,
            selectedRange: $1,
            below: true,
            cell: $2
        ) }
    }

    @objc func insertTableColumnLeft(_ sender: Any? = nil) {
        applyTableEdit("Insert Column Left", sender: sender) { MarkdownTableEditor.insertColumnEdit(
            text: $0,
            selectedRange: $1,
            after: MarkdownTableEditor.startsAtRight(text: $0, selectedRange: $1, cell: $2),
            cell: $2
        ) }
    }

    @objc func insertTableColumnRight(_ sender: Any? = nil) {
        applyTableEdit("Insert Column Right", sender: sender) { MarkdownTableEditor.insertColumnEdit(
            text: $0,
            selectedRange: $1,
            after: !MarkdownTableEditor.startsAtRight(text: $0, selectedRange: $1, cell: $2),
            cell: $2
        ) }
    }

    @objc func deleteTableRow(_ sender: Any? = nil) {
        applyTableEdit("Delete Row", sender: sender) { MarkdownTableEditor.deleteRowEdit(
            text: $0,
            selectedRange: $1,
            cell: $2
        ) }
    }

    @objc func deleteTableColumn(_ sender: Any? = nil) {
        applyTableEdit("Delete Column", sender: sender) { MarkdownTableEditor.deleteColumnEdit(
            text: $0,
            selectedRange: $1,
            cell: $2
        ) }
    }

    @objc func moveTableRowUp(_ sender: Any? = nil) {
        applyTableEdit("Move Row Up", sender: sender) { MarkdownTableEditor.moveRowEdit(
            text: $0,
            selectedRange: $1,
            up: true,
            cell: $2
        ) }
    }

    @objc func moveTableRowDown(_ sender: Any? = nil) {
        applyTableEdit("Move Row Down", sender: sender) { MarkdownTableEditor.moveRowEdit(
            text: $0,
            selectedRange: $1,
            up: false,
            cell: $2
        ) }
    }

    @objc func moveTableColumnLeft(_ sender: Any? = nil) {
        applyTableEdit("Move Column Left", sender: sender) { MarkdownTableEditor.moveColumnEdit(
            text: $0,
            selectedRange: $1,
            towardFirst: !MarkdownTableEditor.startsAtRight(text: $0, selectedRange: $1, cell: $2),
            cell: $2
        ) }
    }

    @objc func moveTableColumnRight(_ sender: Any? = nil) {
        applyTableEdit("Move Column Right", sender: sender) { MarkdownTableEditor.moveColumnEdit(
            text: $0,
            selectedRange: $1,
            towardFirst: MarkdownTableEditor.startsAtRight(text: $0, selectedRange: $1, cell: $2),
            cell: $2
        ) }
    }

    @objc func alignTableColumnLeft(_ sender: Any? = nil) {
        applyTableEdit("Align Column Left", sender: sender) { MarkdownTableEditor.setColumnAlignmentEdit(
            text: $0,
            selectedRange: $1,
            alignment: .left,
            cell: $2
        ) }
    }

    @objc func alignTableColumnCenter(_ sender: Any? = nil) {
        applyTableEdit("Align Column Center", sender: sender) { MarkdownTableEditor.setColumnAlignmentEdit(
            text: $0,
            selectedRange: $1,
            alignment: .center,
            cell: $2
        ) }
    }

    @objc func alignTableColumnRight(_ sender: Any? = nil) {
        applyTableEdit("Align Column Right", sender: sender) { MarkdownTableEditor.setColumnAlignmentEdit(
            text: $0,
            selectedRange: $1,
            alignment: .right,
            cell: $2
        ) }
    }

    @objc func clearTableColumnAlignment(_ sender: Any? = nil) {
        applyTableEdit("Clear Column Alignment", sender: sender) { MarkdownTableEditor.setColumnAlignmentEdit(
            text: $0,
            selectedRange: $1,
            alignment: .none,
            cell: $2
        ) }
    }

    @objc func reflowTable(_ sender: Any? = nil) {
        applyTableEdit("Format Table", sender: sender) { MarkdownTableEditor.reflowEdit(
            text: $0,
            selectedRange: $1,
            cell: $2
        ) }
    }

    @objc func sortTableColumnAscending(_ sender: Any? = nil) {
        applyTableEdit("Sort Column Ascending", sender: sender) { MarkdownTableEditor.sortRowsEdit(
            text: $0,
            selectedRange: $1,
            ascending: true,
            cell: $2
        ) }
    }

    @objc func sortTableColumnDescending(_ sender: Any? = nil) {
        applyTableEdit("Sort Column Descending", sender: sender) { MarkdownTableEditor.sortRowsEdit(
            text: $0,
            selectedRange: $1,
            ascending: false,
            cell: $2
        ) }
    }

    private func applyTableEdit(
        _ actionName: String,
        sender: Any?,
        _ makeEdit: (String, NSRange, MarkdownTableEditor.StructuralCell?) -> MarkdownBlockEdit?
    ) {
        guard isCommandTargetWindow else { return }
        let menuTarget = (sender as? NSMenuItem)?.representedObject as? RenderedTableMenuTarget
        if let menuTarget {
            guard !sourceCodeMode, menuTarget.sessionID == installedDocumentSessionID,
                  menuTarget.textVersion == textVersion,
                  textView.frozenTableBlock(containing: menuTarget.cell.carrierLocation) != nil else { return }
        }
        let activeCell = textView.activeTableCellField?.editContext
        if let cell = menuTarget?.cell ?? activeCell {
            applyRenderedTableEdit(cell, afterCommitting: activeCell, actionName: actionName, using: makeEdit)
        } else if isActiveEditor, !textView.hasMarkedText(), let range = singleSelectedRange(),
                  let edit = sourceTableEdit(at: range, using: { makeEdit($0, $1, nil) }) {
            apply(edit, actionName: actionName)
        }
    }

    private func sourceTableEdit(
        at range: NSRange, using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        // A keystroke may have just completed the separator, or a pipe row
        // may be an example inside a code fence. Use the current syntax.
        if !textView.hasCurrentRenderedSource || lastRenderedSnapshot?.sourceCodeMode != sourceCodeMode {
            applyMarkdownRendering(preservingSelection: true)
        }
        let caret = range.location
        guard let table = tableContextRange(at: caret) else { return nil }
        if !sourceCodeMode, let grid = textView.frozenTableBlock(containing: caret),
           caret == grid.location || caret == NSMaxRange(grid) { return nil }
        if MarkdownBlockquote.markerRun(atLineStart: table.location, in: textView.string as NSString).depth > 0 {
            return MarkdownTableEditor.editQuotedTable(
                text: textView.string, tableRange: table, caret: caret, using: makeEdit
            )
        }
        return makeEdit(textView.string, range)
    }

    private func applyRenderedTableEdit(
        _ cell: TableCellEditContext,
        afterCommitting activeCell: TableCellEditContext?,
        actionName: String,
        using makeEdit: (String, NSRange, MarkdownTableEditor.StructuralCell?) -> MarkdownBlockEdit?
    ) {
        let position = MarkdownTableEditor.StructuralCell(row: cell.sourceRow, column: cell.column)
        func edit(at carrier: Int) -> MarkdownBlockEdit? {
            textView.editRenderedTable(at: carrier) { source, range in
                makeEdit(source, range, position)
            }
        }
        // A command like moving the first row up should leave a live cell
        // draft untouched. Reuse the result if committing did not change it.
        guard let beforeCommit = edit(at: cell.carrierLocation) else { return }
        let previousVersion = textVersion
        let priorLength = sourceTextStorage.length
        let fieldEditor = textView.activeTableCellField?.currentEditor()
        let hadCellFocus = fieldEditor != nil && textView.window?.firstResponder === fieldEditor
        textView.dismissTableCellEditor(commit: true)

        // A draft in an earlier table can shift the clicked table's offset.
        let precedingDraft = activeCell.map { $0.carrierLocation < cell.carrierLocation } ?? false
        let carrier = cell.carrierLocation + (precedingDraft ? sourceTextStorage.length - priorLength : 0)
        let returnsToCell = activeCell?.carrierLocation == cell.carrierLocation
            && activeCell?.displayRow == cell.displayRow
            && activeCell?.column == cell.column
            && textView.quoteTableRange(at: carrier)
            .map { textView.editableCaretBesideFrozenTable($0, forward: true) == nil } == true
        guard let edit = textVersion == previousVersion ? beforeCommit : edit(at: carrier) else { return }
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: textView.documentCaretBeforeTable(carrierLocation: carrier, after: edit),
            actionName: actionName,
            preservesScrollOrigin: true
        )
        if returnsToCell {
            applyMarkdownRendering(preservingSelection: true)
            forceVisibleTextLayout()
            textView.resumeEditingQuotedTable(at: edit.selectedRangeAfterEdit.location)
        } else if hadCellFocus {
            let viewport = scrollView.contentView.bounds.origin
            textView.window?.makeFirstResponder(textView)
            if scrollView.contentView.bounds.origin != viewport {
                scrollView.contentView.scroll(to: viewport)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }
}
