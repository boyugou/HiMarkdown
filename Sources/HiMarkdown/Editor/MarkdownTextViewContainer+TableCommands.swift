import AppKit

extension MarkdownTextViewContainer {
    func applyTableNewRowEdit() -> Bool {
        guard let selectedRange = singleSelectedRange() else { return false }
        let source = textView.string as NSString
        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = source.substring(with: lineRange)
        guard line.trimmingCharacters(in: .whitespaces).contains("|"),
              isTableContextAvailable(at: selectedRange.location),
              let edit = MarkdownTableEditor.tabNavigation(
                  text: textView.string,
                  selectedRange: NSRange(location: lineRange.location + lineRange.length - 1, length: 0),
                  isBackward: false
              ),
              case .insertEdit(let blockEdit) = edit else {
            return false
        }
        apply(blockEdit)
        return true
    }

    func applyTableTabNavigation(isBackward: Bool) -> Bool {
        // Parser-derived gate, mirroring applyTableNewRowEdit: a prose line
        // that merely contains pipes must keep Tab as indentation — at line
        // end the navigation would otherwise APPEND an orphan `|    |` row.
        guard let selectedRange = singleSelectedRange(),
              isTableContextAvailable(at: selectedRange.location),
              let result = MarkdownTableEditor.tabNavigation(
                  text: textView.string,
                  selectedRange: selectedRange,
                  isBackward: isBackward
              ) else {
            return false
        }

        switch result {
        case .moveCursor(let range):
            textView.setSelectedRange(range)
            return true
        case .insertEdit(let edit):
            apply(edit, actionName: "Insert Row")
            return true
        }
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
        } else if isActiveEditor, let range = singleSelectedRange(),
                  let edit = makeEdit(textView.string, range, nil) {
            apply(edit, actionName: actionName)
        }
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
