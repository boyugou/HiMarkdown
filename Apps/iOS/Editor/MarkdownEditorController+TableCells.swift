import UIKit
import MarkdownCore
import MarkdownRender
import EditorKit

/// In-place table cell editing for the iOS editor, mirroring macOS: a tap on
/// a frozen table grid opens a wrapping text view over the tapped cell. Done
/// or tapping away commits through the shared `setCellTextEdit` calculator
/// (display-form text, `\|`/`\\` re-escaped exactly once).
extension MarkdownEditorController {
    struct TableCellContext {
        let carrierLocation: Int
        let displayRow: Int
        let displayColumn: Int
        let cellRect: CGRect
        let displayText: String
        let isHeader: Bool
        let displayRowCount: Int
        let columnCount: Int
        let horizontalPadding: CGFloat
        let scale: CGFloat
        let textAlignment: NSTextAlignment
        /// The table has no header line; its grid shows no header band, so
        /// display row 0 is the first data row and `sourceRowIndex` shifts by two.
        let isHeaderless: Bool
    }

    func tableCellContext(carrierLocation: Int, displayRow: Int, displayColumn: Int) -> TableCellContext? {
        let storage = textView.textStorage
        guard let frame = textView.tableGlyphFrame(forCarrierAt: carrierLocation), frame.width > 0,
              let glyph = storage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLocation, effectiveRange: nil) as? MarkdownBlockImageGlyph,
              let layout = glyph.tableLayout, let nativeCellRect = layout.cellRect(row: displayRow, column: displayColumn),
              let table = MarkdownTableEditor.parseTableBlock(text: storage.string, cursorLocation: carrierLocation, allowHeaderless: true),
              table.blockRange.location == carrierLocation else { return nil }
        let scale = frame.width / max(1, layout.totalWidth)
        let sourceRow = MarkdownTableEditor.sourceRowIndex(forDisplayRow: displayRow, isHeaderless: table.isHeaderless)
        guard sourceRow < table.cells.count else { return nil }
        let sourceCells = table.cells[sourceRow]
        let sourceText = displayColumn < sourceCells.count ? sourceCells[displayColumn] : ""
        let viewRect = CGRect(
            x: frame.minX + nativeCellRect.minX * scale,
            y: frame.minY + nativeCellRect.minY * scale,
            width: nativeCellRect.width * scale,
            height: nativeCellRect.height * scale
        )
        return TableCellContext(
            carrierLocation: carrierLocation,
            displayRow: displayRow,
            displayColumn: displayColumn,
            cellRect: viewRect,
            displayText: MarkdownTableModel.editingText(forSourceCell: sourceText, syntaxOptions: syntaxOptions),
            isHeader: !table.isHeaderless && displayRow == 0,
            displayRowCount: layout.rowCount,
            columnCount: layout.columnCount,
            horizontalPadding: layout.cellPadX * scale,
            scale: scale,
            textAlignment: cellTextAlignment(in: table, column: displayColumn),
            isHeaderless: table.isHeaderless
        )
    }

    private func cellTextAlignment(in table: MarkdownTableEditor.TableBlock, column: Int) -> NSTextAlignment {
        guard table.cells.count > 1, column < table.cells[1].count else { return .left }
        let marker = table.cells[1][column].trimmingCharacters(in: .whitespaces)
        guard marker.hasSuffix(":") else { return .left }
        return marker.hasPrefix(":") ? .center : .right
    }

    /// Opens the in-place editor for the tapped cell. Returns false when the
    /// point is not a table cell.
    @discardableResult
    func beginTableCellEdit(at point: CGPoint) -> Bool {
        // Capture the cell under the finger while the user can still see it.
        // A commit can reflow both axes and shift later tables in the source.
        guard let hit = textView.tableCellHit(at: point) else { return false }
        let oldLength = textView.textStorage.length
        let oldCarrier = activeCellField?.context?.carrierLocation
        func openTarget() {
            var carrier = hit.carrierLocation
            if let oldCarrier, carrier > oldCarrier { carrier += textView.textStorage.length - oldLength }
            reopenCellEditor(carrierLocation: carrier, displayRow: hit.row, displayColumn: hit.column)
        }
        if let field = activeCellField { commitCellEditor(field, then: openTarget) }
        else { openTarget() }
        return true
    }

    /// Move in reading order and grow the table at its end. A hardware
    /// Shift-Tab before the first cell commits and closes the editor.
    func navigateActiveCellEditor(forward: Bool) {
        guard let field = activeCellField, field.markedTextRange == nil, let context = field.context else { return }
        commitCellEditor(field) { openAdjacentCell(to: context, forward: forward) }
    }

    private func openAdjacentCell(to context: TableCellContext, forward: Bool) {
        var row = context.displayRow
        var column = context.displayColumn + (forward ? 1 : -1)
        if column >= context.columnCount { row += 1; column = 0 }
        if column < 0 { row -= 1; column = context.columnCount - 1 }
        if row >= context.displayRowCount {
            guard forward else { return }
            appendRowAndEditFirstCell(after: context)
            return
        }
        guard row >= 0 else { return }
        reopenCellEditor(carrierLocation: context.carrierLocation, displayRow: row, displayColumn: column)
    }

    private func appendRowAndEditFirstCell(after context: TableCellContext) {
        let source = textView.textStorage.string as NSString
        // Anchor inside the table's LAST line: the carrier starts the block;
        // walk display rows to the final data row's line.
        guard let table = MarkdownTableEditor.parseTableBlock(text: source as String, cursorLocation: context.carrierLocation, allowHeaderless: true) else { return }
        let lastLineProbe = max(table.blockRange.location, NSMaxRange(table.blockRange) - 1)
        let lastLineRange = source.lineRange(for: NSRange(location: lastLineProbe, length: 0))
        guard let edit = MarkdownTableEditor.insertRowEdit(
            text: source as String,
            selectedRange: NSRange(location: lastLineRange.location, length: 0),
            below: true
        ) else { return }
        apply(replacementRange: edit.replacementRange,
              replacementString: edit.replacementString,
              selectedAfter: edit.selectedRangeAfterEdit)
        reopenCellEditor(carrierLocation: context.carrierLocation, displayRow: context.displayRowCount, displayColumn: 0)
    }

    /// Commit and row insertion render synchronously. Resolve the updated grid
    /// now so a later tap, document close, or reload always wins focus.
    private func reopenCellEditor(carrierLocation: Int, displayRow: Int, displayColumn: Int) {
        guard let context = tableCellContext(carrierLocation: carrierLocation, displayRow: displayRow, displayColumn: displayColumn) else { return }
        presentCellEditor(for: context)
    }

    private func presentCellEditor(for context: TableCellContext) {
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
        field.layer.cornerRadius = 3
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.onCommit = { [weak self] field in
            self?.commitCellEditor(field)
        }
        field.onCancel = { [weak self] in
            self?.cancelActiveCellEditor()
            self?.applyRendering(preservingSelection: true)
        }
        field.onNavigate = { [weak self] forward in
            self?.navigateActiveCellEditor(forward: forward)
        }
        textView.addSubview(field.readingMask)
        textView.addSubview(field)
        activeCellField = field
        field.selectedRange = NSRange(location: field.text.utf16.count, length: 0)
        updateActiveCellEditorViewport()
        field.becomeFirstResponder()
    }

    /// Keep a tall cell editable inside the keyboard's visible viewport. The
    /// reading content stays frozen until commit; overflow scrolls inside the cell
    /// of placing its caret below the keyboard or covering another table row.
    func updateActiveCellEditorViewport(rebuildGeometry: Bool = false) {
        guard let field = activeCellField, var context = field.context else { return }
        if rebuildGeometry {
            guard let resized = tableCellContext(carrierLocation: context.carrierLocation, displayRow: context.displayRow, displayColumn: context.displayColumn) else { return }
            context = resized
        }
        field.context = context
        let style = tableCellEditorStyle(for: context)
        let font = style.font.withSize(style.font.pointSize * context.scale)
        if field.font != font { field.font = font }
        field.horizontalTextInset = max(0, context.horizontalPadding - 1)
        field.minimumVerticalInset = max(0, MarkdownTableGridLayout.defaultCellPadY * context.scale - 1)
        var frame = context.cellRect.insetBy(dx: 1, dy: 1)
        field.readingMask.frame = frame
        let available = max(44, textView.bounds.height - textView.adjustedContentInset.top - textView.adjustedContentInset.bottom - 16)
        frame.size.height = min(frame.height, available)
        field.frame = frame
        field.setNeedsLayout()
        textView.scrollRectToVisible(frame.insetBy(dx: 0, dy: -4), animated: false)
        field.scrollRangeToVisible(field.selectedRange)
    }

    func reflowActiveCellEditorAfterResize(contentWidthChanged: Bool) {
        guard let field = activeCellField else { return }
        // Width changes need a new grid raster. Only attributes are rebuilt;
        // the field keeps its draft, native selection, and marked text while
        // the unchanged source supplies the new cell geometry.
        if contentWidthChanged {
            activeCellField = nil
            applyRendering(preservingSelection: true)
            activeCellField = field
        }
        updateActiveCellEditorViewport(rebuildGeometry: true)
    }

    /// Commits and dismisses the active cell editor (no-op when none).
    func commitActiveCellEditor() {
        guard let field = activeCellField else { return }
        commitCellEditor(field)
    }

    /// Keep an already hit-tested document target across the source replacement.
    /// A table carrier stays anchored. Targets after the edited table move by
    /// the replacement's UTF-16 length difference.
    func commitActiveCellEditor(preservingLocation location: Int) -> Int {
        guard let field = activeCellField, let editing = field.context else { return location }
        let oldLength = textView.textStorage.length
        commitCellEditor(field)
        return location > editing.carrierLocation ? location + (textView.textStorage.length - oldLength) : location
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

    private func commitCellEditor(_ field: TableCellField, then openNext: () -> Void = {}) {
        guard field === activeCellField else { return }
        field.unmarkText()
        activeCellField = nil
        defer {
            // Rebuild the table before resolving the destination. Hand off first
            // responder directly before detaching the old input, so UIKit can
            // keep the keyboard and accessory at their current height.
            applyRendering(preservingSelection: true)
            openNext()
            field.removeFromSuperview()
        }
        guard let context = field.context else { return }
        let newText = field.text ?? ""
        guard !newText.isLiterallyEqual(to: context.displayText) else { return }
        let source = textView.textStorage.string
        guard let edit = MarkdownTableEditor.setCellTextEdit(
            text: source,
            selectedRange: NSRange(location: context.carrierLocation, length: 0),
            row: MarkdownTableEditor.sourceRowIndex(forDisplayRow: context.displayRow, isHeaderless: context.isHeaderless),
            column: context.displayColumn,
            newText: newText, syntaxOptions: syntaxOptions
        ) else { return }
        apply(replacementRange: edit.replacementRange,
              replacementString: edit.replacementString,
              selectedAfter: edit.selectedRangeAfterEdit)
        Haptics.created()
    }
}
