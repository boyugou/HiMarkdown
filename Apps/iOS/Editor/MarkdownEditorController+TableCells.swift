import EditorKit
import MarkdownCore
import MarkdownRender
import PlatformKit
import UIKit

/// In-place table cell editing for the iOS editor, mirroring macOS: a tap on
/// a frozen table grid opens a wrapping text view over the tapped cell. Done
/// or tapping away commits through the shared `setCellTextEdit` calculator
/// (display-form text, `\|`/`\\` re-escaped exactly once).
extension MarkdownEditorController {
    struct TableCellContext {
        let carrierLocation: Int
        fileprivate(set) var sourceRevision: UInt64
        let tableRange: NSRange
        let isQuoted: Bool
        let displayRow: Int
        let displayColumn: Int
        let cellRect: CGRect
        let displayText: String
        let isHeader: Bool
        let displayRowCount: Int
        let columnCount: Int
        let horizontalPadding: CGFloat
        let scale: CGFloat
        let alignment: MarkdownColumnAlignment
        let textAlignment: NSTextAlignment
        /// The table has no header line; its grid shows no header band, so
        /// display row 0 is the first data row and `sourceRowIndex` shifts by two.
        let isHeaderless: Bool
    }

    func tableCellContext(carrierLocation: Int, displayRow: Int, displayColumn: Int) -> TableCellContext? {
        let storage = textView.textStorage
        guard hasCurrentRenderedSource,
              let tableRange = textView.renderedTableRange(forCarrierAt: carrierLocation),
              let frame = textView.tableGlyphFrame(forCarrierAt: carrierLocation), frame.width > 0,
              let glyph = storage.attribute(
                  .hiMarkdownBlockImageGlyph,
                  at: carrierLocation,
                  effectiveRange: nil
              ) as? MarkdownBlockImageGlyph,
              let layout = glyph.tableLayout, let viewRect = layout.cellRect(
                  row: displayRow,
                  column: displayColumn,
                  in: frame
              ),
              let table = glyph.tableCells else { return nil }
        let scale = frame.width / max(1, layout.totalWidth)
        let sourceRow = MarkdownTableEditor.sourceRowIndex(forDisplayRow: displayRow, isHeaderless: table.isHeaderless)
        guard let sourceText = table.sourceText(row: sourceRow, column: displayColumn) else { return nil }
        return TableCellContext(
            carrierLocation: carrierLocation,
            sourceRevision: parseCache.characterRevision,
            tableRange: tableRange,
            isQuoted: MarkdownBlockquote.markerRun(atLineStart: tableRange.location, in: storage.string as NSString)
                .depth > 0,
            displayRow: displayRow,
            displayColumn: displayColumn,
            cellRect: viewRect,
            displayText: MarkdownTableModel.editingText(forSourceCell: sourceText, syntaxOptions: syntaxOptions),
            isHeader: !table.isHeaderless && displayRow == 0,
            displayRowCount: layout.rowCount,
            columnCount: layout.columnCount,
            horizontalPadding: layout.cellPadX * scale,
            scale: scale,
            alignment: table.alignment(at: displayColumn),
            textAlignment: layout.textAlignment(for: table.alignment(at: displayColumn)),
            isHeaderless: table.isHeaderless
        )
    }

    /// Opens the in-place editor for the tapped cell. Returns false when the
    /// point is not a table cell.
    @discardableResult
    func beginTableCellEdit(at point: CGPoint) -> Bool {
        // Capture the cell under the finger while the user can still see it.
        // A commit can reflow both axes and shift later tables in the source.
        guard var hit = textView.tableCellHit(at: point) else { return false }
        if !hasCurrentRenderedSource {
            applyRendering(preservingSelection: true)
            guard hasCurrentRenderedSource, let refreshed = textView.tableCellHit(at: point) else { return false }
            hit = refreshed
        }
        // A viewport-limited field can leave part of its own grid cell exposed
        // below the editor. Keep its draft and selection when that area is tapped.
        if let field = activeCellField, let context = field.context, isCurrentCellSource(context),
           context.carrierLocation == hit.carrierLocation, context.displayRow == hit.row,
           context.displayColumn == hit.column {
            field.becomeFirstResponder()
            return true
        }
        let caret = textView.tableGlyphFrame(forCarrierAt: hit.carrierLocation).flatMap { frame in
            let glyph = textView.textStorage.attribute(
                .hiMarkdownBlockImageGlyph,
                at: hit.carrierLocation,
                effectiveRange: nil
            ) as? MarkdownBlockImageGlyph
            return glyph?.tableCellEditingOffset(at: point, in: frame, row: hit.row, column: hit.column)
        }
        func openTarget(after edit: MarkdownBlockEdit?) {
            let carrier = edit.map { offsetAfterTableEdit(hit.carrierLocation, edit: $0) } ?? hit.carrierLocation
            reopenCellEditor(
                carrierLocation: carrier,
                displayRow: hit.row,
                displayColumn: hit.column,
                editingOffset: caret
            )
        }
        if let field = activeCellField { commitCellEditor(field, then: openTarget) }
        else { openTarget(after: nil) }
        return true
    }

    /// Move in reading order and grow the table at its end. A hardware
    /// Shift-Tab before the first cell commits and closes the editor.
    func navigateActiveCellEditor(forward: Bool) {
        guard let field = activeCellField, field.markedTextRange == nil, let context = field.context else { return }
        if forward, context.displayRow == context.displayRowCount - 1,
           context.displayColumn == context.columnCount - 1 {
            appendRowSavingCell(field, context: context)
            return
        }
        commitCellEditor(field) { _ in openAdjacentCell(to: context, forward: forward) }
    }

    private func openAdjacentCell(to context: TableCellContext, forward: Bool) {
        var row = context.displayRow
        var column = context.displayColumn + (forward ? 1 : -1)
        if column >= context.columnCount { row += 1; column = 0 }
        if column < 0 { row -= 1; column = context.columnCount - 1 }
        guard (0..<context.displayRowCount).contains(row) else { return }
        reopenCellEditor(carrierLocation: context.carrierLocation, displayRow: row, displayColumn: column)
    }

    private func appendRowSavingCell(_ field: TableCellField, context: TableCellContext) {
        guard isCurrentCellSource(context) else {
            cancelActiveCellEditor()
            applyRendering(preservingSelection: true)
            return
        }
        let row = MarkdownTableEditor.sourceRowIndex(
            forDisplayRow: context.displayRow,
            isHeaderless: context.isHeaderless
        )
        guard let edit = editRenderedTable(context, using: { source, carrier in
            MarkdownTableEditor.appendRowSavingCellEdit(
                text: source,
                selectedRange: carrier,
                row: row,
                column: context.displayColumn,
                draft: field.text ?? "",
                syntaxOptions: syntaxOptions
            )
        }) else { return }
        applyTableRowInsertion(edit, from: field, context: context)
    }

    func editRenderedTable(
        _ context: TableCellContext, using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        let source = textView.textStorage.string
        let carrier = context.carrierLocation
        if context.isQuoted {
            return MarkdownTableEditor.editQuotedTable(
                text: source,
                tableRange: context.tableRange,
                caret: carrier,
                using: makeEdit
            )
        }
        return makeEdit(source, NSRange(location: carrier, length: 0))
    }

    /// The cell field owns its caret. Keep the document selection anchored to
    /// the same text even when the edit changes the number of UTF-16 units.
    private func applyTableFieldEdit(_ edit: MarkdownBlockEdit, context: TableCellContext) {
        let selection = textView.selectedRange
        let range = edit.replacementRange
        let selectedAfter: NSRange
        if MarkdownSelectionRangeValidator.isValid(selection, sourceLength: textView.textStorage.length) {
            let start = offsetAfterTableEdit(selection.location, edit: edit, movesAtInsertion: selection.length == 0)
            let end = offsetAfterTableEdit(NSMaxRange(selection), edit: edit, movesAtInsertion: selection.length == 0)
            selectedAfter = NSRange(location: start, length: end - start)
        } else {
            selectedAfter = NSRange(location: range.location, length: 0)
        }
        // UIKit's own inverse selects the restored text. That exposes the pipe
        // source, and the next Return splits the row.
        let table = context.tableRange
        let touchesTable = selection.location <= NSMaxRange(table) && NSMaxRange(selection) >= table.location
        let caret = touchesTable
            ? editableCaretBesideTable(table, forward: true) ?? editableCaretBesideTable(table, forward: false)
            : selection.location
        let before = caret.map { EditUndoDestination(location: $0) }
            ?? EditUndoDestination(location: NSMaxRange(table), cell: .init(context))
        performEdit(
            range: range,
            replacement: edit.replacementString,
            from: before,
            to: EditUndoDestination(
                location: offsetAfterTableEdit(before.location, edit: edit, movesAtInsertion: true)
            ),
            manager: textView.undoManager,
            revealSelection: false
        )
        let length = textView.textStorage.length
        if selectedAfter != textView.selectedRange, NSMaxRange(selectedAfter) <= length {
            textView.selectedRange = selectedAfter
        }
    }

    func offsetAfterTableEdit(_ offset: Int, edit: MarkdownBlockEdit, movesAtInsertion: Bool = false) -> Int {
        let range = edit.replacementRange
        if offset < range.location || (offset == range.location && (range.length > 0 || !movesAtInsertion)) {
            return offset
        }
        return range.location + edit.replacementString.utf16.count + max(0, offset - NSMaxRange(range))
    }

    /// Commit and row insertion render synchronously. Resolve the updated grid
    /// now so a later tap, document close, or reload always wins focus.
    func reopenCellEditor(carrierLocation: Int, displayRow: Int, displayColumn: Int, editingOffset: Int? = nil) {
        guard let context = tableCellContext(
            carrierLocation: carrierLocation,
            displayRow: displayRow,
            displayColumn: displayColumn
        ) else { return }
        presentCellEditor(for: context, editingOffset: editingOffset)
    }

    func presentCellEditor(for context: TableCellContext, editingOffset: Int? = nil) {
        let field = TableCellField(context: context)
        field.text = context.displayText
        let style = tableCellEditorStyle(for: context)
        field.font = style.font.withSize(style.font.pointSize * context.scale)
        field.textColor = style.text
        field.backgroundColor = style.background
        field.readingMask.backgroundColor = style.background
        field.horizontalTextInset = max(0, context.horizontalPadding - 1)
        field.minimumVerticalInset = max(0, MarkdownTableGridLayout.defaultCellPadY * context.scale - 1)
        field.textAlignment = context.textAlignment
        field.tintColor = textView.tintColor
        field.keyboardAppearance = textView.keyboardAppearance
        field.layer.borderColor = textView.tintColor.cgColor
        field.layer.borderWidth = 1.5
        field.layer.cornerRadius = CornerRadius.mark
        field.onCommit = { [weak self] field, reason in
            self?.commitCellEditor(field, reason: reason)
        }
        field.onCancel = { [weak self] in
            self?.cancelActiveCellEditor()
            self?.applyRendering(preservingSelection: true)
        }
        field.onHeightChange = { [weak self] in self?.revealCaretOfActiveCellEditor() }
        field.onNavigate = { [weak self] forward in
            self?.navigateActiveCellEditor(forward: forward)
        }
        field.onDocumentHistory = { [weak self] field, redo in
            self?.performTableDocumentHistory(from: field, redo: redo) == true
        }
        field.controls.allowsHistory = { [weak self] redo in
            guard let manager = self?.textView.undoManager else { return false }
            return redo ? manager.canRedo : manager.canUndo
        }
        field.controls.allowsTableCommand = { [weak self, weak field] command in
            guard let self, let context = field?.context else { return false }
            return allows(command, in: context)
        }
        field.controls.onTableCommand = { [weak self] in self?.perform($0) }
        textView.addSubview(field.readingMask)
        textView.addSubview(field)
        activeCellField = field
        let end = field.text.utf16.count
        field.selectedRange = NSRange(location: min(editingOffset ?? end, end), length: 0)
        updateActiveCellEditorViewport()
        field.typingHelpCoordinator.update()
        field.becomeFirstResponder()
    }

    /// Keep a tall cell editable inside the keyboard's visible viewport. The
    /// reading content stays frozen until commit; a longer draft covers the rows
    /// below, and one taller than the viewport scrolls inside the field.
    func updateActiveCellEditorViewport() {
        guard let field = activeCellField, let context = field.context else { return }
        refreshTableCellDraft(field)
        field.horizontalTextInset = max(0, context.horizontalPadding - 1)
        field.minimumVerticalInset = max(0, MarkdownTableGridLayout.defaultCellPadY * context.scale - 1)
        let frame = context.cellRect.insetBy(dx: 1, dy: 1)
        field.readingMask.frame = frame
        let available = max(
            44,
            textView.bounds.height - textView.adjustedContentInset.top - textView.adjustedContentInset.bottom - 16
        )
        let bottom = max(textView.contentSize.height, available)
        field.place(in: frame, maximumHeight: available, bottom: bottom)
        field.layoutIfNeeded()
        scrollDocument(toShow: field.frame.insetBy(dx: 0, dy: -4))
        field.scrollRangeToVisible(field.selectedRange)
    }

    /// The caret line of a field that just grew can be below the keyboard.
    private func revealCaretOfActiveCellEditor() {
        guard let field = activeCellField, let caret = field.selectedTextRange?.end else { return }
        let line = field.convert(field.caretRect(for: caret), to: textView)
        guard line.minY.isFinite, line.maxY.isFinite else { return }
        scrollDocument(toShow: line.insetBy(dx: 0, dy: -8))
    }

    /// Moves the document by the least that brings `rect` between the navigation
    /// bar and the keyboard. Its top edge wins when it is taller than that.
    private func scrollDocument(toShow rect: CGRect) {
        let inset = textView.adjustedContentInset
        let viewport = textView.bounds.inset(by: inset)
        var y = textView.contentOffset.y
        y += max(0, rect.maxY - viewport.maxY)
        y = min(y, rect.minY - inset.top)
        let last = max(-inset.top, textView.contentSize.height + inset.bottom - textView.bounds.height)
        y = min(max(y, -inset.top), last)
        guard abs(y - textView.contentOffset.y) > 0.5 else { return }
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: y), animated: false)
    }

    func reflowActiveCellEditor(rebuildGrid: Bool) {
        guard let field = activeCellField, let context = field.context else { return }
        guard isCurrentCellSource(context) else {
            cancelActiveCellEditor()
            applyRendering(preservingSelection: true)
            return
        }
        // Keep the native field and its marked text while rebuilding the
        // underlying grid after a width change or a verified append.
        if rebuildGrid {
            activeCellField = nil
            applyRendering(preservingSelection: true)
            activeCellField = field
        }
        // A new width discards the layout. Until the text above the table has
        // its lines again, the table's position is an estimate, and the field
        // would stay there when the table moves.
        textView.layoutManager.ensureLayout(
            forCharacterRange: NSRange(location: 0, length: context.carrierLocation + 1)
        )
        if let updated = tableCellContext(
            carrierLocation: context.carrierLocation,
            displayRow: context.displayRow,
            displayColumn: context.displayColumn
        ) {
            field.context = updated
            updateActiveCellEditorViewport()
        } else if rebuildGrid {
            // A narrower column can leave a table in source form. Write the
            // draft into its captured source interval before closing the field.
            commitCellEditor(field)
        }
    }

    /// Commits and dismisses the active cell editor (no-op when none).
    func commitActiveCellEditor() {
        guard let field = activeCellField else { return }
        commitCellEditor(field)
    }

    /// Keep an already hit-tested document target across the source replacement.
    /// A table carrier stays anchored. Other targets follow the actual edit.
    func commitActiveCellEditor(preservingLocation location: Int) -> Int {
        guard let field = activeCellField else { return location }
        var adjusted = location
        commitCellEditor(field) { edit in
            if let edit { adjusted = offsetAfterTableEdit(location, edit: edit) }
        }
        return adjusted
    }

    /// Dismisses the active cell editor WITHOUT writing its text back — for when the
    /// document source is being replaced wholesale (a remote/iCloud reload). The
    /// field's context points into the OLD source, so committing it would land at
    /// wrong offsets or overwrite the incoming content. The caller re-renders the
    /// new source.
    func cancelActiveCellEditor() {
        guard let field = activeCellField else { return }
        field.removeFromSuperview()
        if activeCellField === field { activeCellField = nil }
    }

    /// A shortcut can append while the cell field owns the selection. Its
    /// offsets remain valid only when the original document is an exact prefix.
    func appendDocumentSuffix(_ suffix: String) throws {
        guard !suffix.isEmpty else { return }
        let field = activeCellField
        if let field, field.context.map(isCurrentCellSource) != true {
            throw CocoaError(.fileWriteUnknown)
        }

        let storage = textView.textStorage
        let end = NSRange(location: storage.length, length: 0)
        let expected = field == nil ? nil : storage.string + suffix
        apply(replacementRange: end, replacementString: suffix, selectedAfter: textView.selectedRange)
        guard storage.length == end.location + suffix.utf16.count else { throw CocoaError(.fileWriteUnknown) }

        if let field, field === activeCellField, let expected {
            guard storage.string.isLiterallyEqual(to: expected) else { throw CocoaError(.fileWriteUnknown) }
            field.context?.sourceRevision = parseCache.characterRevision
            // A suffix can add rows to this very table. Refresh hit testing
            // and the destination for Done before the next user action.
            reflowActiveCellEditor(rebuildGrid: true)
        }
    }

    private func isCurrentCellSource(_ context: TableCellContext) -> Bool {
        parseCache.characterRevision == context.sourceRevision && !textView.textStorage.editedMask
            .contains(.editedCharacters)
    }

    func commitCellEditor(
        _ field: TableCellField,
        reason: TableCellField.CommitReason = .editingEnded,
        then openNext: (MarkdownBlockEdit?) -> Void = { _ in }
    ) {
        guard field === activeCellField else { return }
        field.unmarkText()
        activeCellField = nil
        let context = field.context
        let sourceIsCurrent = context.map(isCurrentCellSource) == true
        var appliedEdit: MarkdownBlockEdit?
        var finishedTable = false
        defer {
            // Rebuild the table before resolving the destination. Hand off first
            // responder directly before detaching the old input, so UIKit can
            // keep the keyboard and accessory at their current height.
            applyRendering(preservingSelection: true)
            if sourceIsCurrent { openNext(appliedEdit) }
            field.dismiss()
            if finishedTable, reason == .done { textView.resignFirstResponder() }
        }
        guard let context, sourceIsCurrent else { return }
        let newText = field.text ?? ""
        let row = MarkdownTableEditor.sourceRowIndex(
            forDisplayRow: context.displayRow,
            isHeaderless: context.isHeaderless
        )
        let edit = newText.isLiterallyEqual(to: context.displayText)
            ? nil
            : editRenderedTable(context) { source, carrier in
                MarkdownTableEditor.setCellTextEdit(
                    text: source,
                    selectedRange: carrier,
                    row: row,
                    column: context.displayColumn,
                    newText: newText,
                    syntaxOptions: syntaxOptions
                )
            }
        if reason != .editingEnded, finishTableCell(context, cellEdit: edit, keepsKeyboard: reason == .returnKey) {
            finishedTable = true
            return
        }
        guard let edit else { return }
        applyTableFieldEdit(edit, context: context)
        appliedEdit = edit
        Haptics.created()
    }
}
