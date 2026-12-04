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

    @objc func insertTableRowAbove() {
        applyTableEdit("Insert Row Above") { MarkdownTableEditor.insertRowEdit(text: $0, selectedRange: $1, below: false) }
    }

    @objc func insertTableRowBelow() {
        applyTableEdit("Insert Row Below") { MarkdownTableEditor.insertRowEdit(text: $0, selectedRange: $1, below: true) }
    }

    @objc func insertTableColumnLeft() {
        applyTableEdit("Insert Column Left") { MarkdownTableEditor.insertColumnEdit(text: $0, selectedRange: $1, after: false) }
    }

    @objc func insertTableColumnRight() {
        applyTableEdit("Insert Column Right") { MarkdownTableEditor.insertColumnEdit(text: $0, selectedRange: $1, after: true) }
    }

    @objc func deleteTableRow() {
        applyTableEdit("Delete Row") { MarkdownTableEditor.deleteRowEdit(text: $0, selectedRange: $1) }
    }

    @objc func deleteTableColumn() {
        applyTableEdit("Delete Column") { MarkdownTableEditor.deleteColumnEdit(text: $0, selectedRange: $1) }
    }

    @objc func moveTableRowUp() {
        applyTableEdit("Move Row Up") { MarkdownTableEditor.moveRowEdit(text: $0, selectedRange: $1, up: true) }
    }

    @objc func moveTableRowDown() {
        applyTableEdit("Move Row Down") { MarkdownTableEditor.moveRowEdit(text: $0, selectedRange: $1, up: false) }
    }

    @objc func moveTableColumnLeft() {
        applyTableEdit("Move Column Left") { MarkdownTableEditor.moveColumnEdit(text: $0, selectedRange: $1, left: true) }
    }

    @objc func moveTableColumnRight() {
        applyTableEdit("Move Column Right") { MarkdownTableEditor.moveColumnEdit(text: $0, selectedRange: $1, left: false) }
    }

    @objc func alignTableColumnLeft() {
        applyTableEdit("Align Column Left") { MarkdownTableEditor.setColumnAlignmentEdit(text: $0, selectedRange: $1, alignment: .left) }
    }

    @objc func alignTableColumnCenter() {
        applyTableEdit("Align Column Center") { MarkdownTableEditor.setColumnAlignmentEdit(text: $0, selectedRange: $1, alignment: .center) }
    }

    @objc func alignTableColumnRight() {
        applyTableEdit("Align Column Right") { MarkdownTableEditor.setColumnAlignmentEdit(text: $0, selectedRange: $1, alignment: .right) }
    }

    @objc func clearTableColumnAlignment() {
        applyTableEdit("Clear Column Alignment") { MarkdownTableEditor.setColumnAlignmentEdit(text: $0, selectedRange: $1, alignment: .none) }
    }

    @objc func reflowTable() {
        applyTableEdit("Format Table") { MarkdownTableEditor.reflowEdit(text: $0, selectedRange: $1) }
    }

    @objc func sortTableColumnAscending() {
        applyTableEdit("Sort Column Ascending") { MarkdownTableEditor.sortRowsEdit(text: $0, selectedRange: $1, ascending: true) }
    }

    @objc func sortTableColumnDescending() {
        applyTableEdit("Sort Column Descending") { MarkdownTableEditor.sortRowsEdit(text: $0, selectedRange: $1, ascending: false) }
    }

    private func applyTableEdit(_ actionName: String, _ makeEdit: (String, NSRange) -> MarkdownBlockEdit?) {
        if let context = textView.activeTableCellField?.editContext, isCommandTargetWindow {
            textView.dismissTableCellEditor(commit: true)
            let returnsToCell = textView.quoteTableRange(at: context.carrierLocation).map {
                textView.editableCaretBesideFrozenTable($0, forward: true) == nil
            } ?? false
            guard let edit = textView.makeRenderedTableCellEdit(context, using: makeEdit) else {
                if returnsToCell {
                    textView.moveCellEditor(toDisplayRow: context.displayRow, displayColumn: context.column,
                                            carrierLocation: context.carrierLocation, caretAtStart: false)
                }
                return
            }
            apply(
                replacementString: edit.replacementString,
                replacementRange: edit.replacementRange,
                selectedRangeAfterEdit: textView.documentCaretBeforeTable(carrierLocation: context.carrierLocation, after: edit),
                actionName: actionName,
                preservesScrollOrigin: true
            )
            if returnsToCell {
                applyMarkdownRendering(preservingSelection: true)
                forceVisibleTextLayout()
                textView.resumeEditingQuotedTable(at: edit.selectedRangeAfterEdit.location)
            }
        } else if isActiveEditor, let range = singleSelectedRange(),
                  let edit = makeEdit(textView.string, range) {
            apply(edit, actionName: actionName)
        }
    }
}
