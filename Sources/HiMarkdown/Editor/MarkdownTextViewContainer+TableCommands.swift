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
        let cameFromGridEdit = textView.activeTableCellField != nil
        guard let selectedRange = tableCommandSelection(),
              let edit = makeEdit(textView.string, selectedRange) else {
            return
        }
        guard cameFromGridEdit else {
            apply(edit, actionName: actionName)
            return
        }
        // From grid-edit mode, the calculator's caret (inside the table)
        // would reveal the pipe source — the asymmetry with Tab-past-end,
        // which appends and STAYS in grid mode. Park the caret before the
        // table BLOCK (the helper expects the block start; the edit's own
        // range can sit mid-table for row/column inserts).
        let blockStart = MarkdownTableEditor.parseTableBlock(
            text: textView.string, cursorLocation: selectedRange.location, allowHeaderless: true
        )?.blockRange.location ?? edit.replacementRange.location
        let outside = NSRange(
            location: textView.visibleCaretLocationBeforeBlock(at: blockStart),
            length: 0
        )
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: outside,
            actionName: actionName,
            preservesScrollOrigin: true
        )
    }

    /// The source range a table structural command should act on.
    ///
    /// When a rendered cell is being edited in the grid, the caret sits *outside*
    /// the table block (so the grid stays concealed), and `isActiveEditor` is
    /// false because the overlay field — not the text view — holds first
    /// responder. In that case commit the in-progress cell edit, then target the
    /// cell that was being edited directly, so structural commands operate on the
    /// expected row/column instead of no-opping. Otherwise act on the caret,
    /// gated on this being the active editor (so background windows don't react).
    private func tableCommandSelection() -> NSRange? {
        if let context = textView.activeTableCellField?.editContext, isCommandTargetWindow {
            textView.dismissTableCellEditor(commit: true)
            guard let location = MarkdownTableEditor.cellCursorLocation(
                text: textView.string,
                containing: context.carrierLocation,
                row: context.sourceRow,
                column: context.column
            ) else { return nil }
            return NSRange(location: location, length: 0)
        }
        guard isActiveEditor, let range = singleSelectedRange() else { return nil }
        return range
    }
}
