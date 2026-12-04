import AppKit

extension MarkdownTextView {
    /// Use the grid's block range as the authority for quoted rows. The table
    /// commands operate on the row bodies and keep the surrounding markers.
    func editRenderedTable(
        at carrierLocation: Int,
        quotedSourceRange: NSRange? = nil,
        using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        if let table = quotedSourceRange ?? quoteTableRange(at: carrierLocation) {
            return MarkdownTableEditor.editQuotedTable(text: string, tableRange: table, caret: carrierLocation, using: makeEdit)
        }
        return makeEdit(string, NSRange(location: carrierLocation, length: 0))
    }

    func documentCaretBeforeTable(carrierLocation: Int, after edit: MarkdownBlockEdit? = nil) -> NSRange {
        let start = frozenTableBlock(containing: carrierLocation)?.location ?? carrierLocation
        let nearby = quoteTableRange(at: carrierLocation).flatMap {
            editableCaretBesideFrozenTable($0, forward: false)
        }
        return tableDocumentSelection(at: nearby ?? visibleCaretLocationBeforeBlock(at: start), after: edit)
    }

    /// The caret belongs to the document and lies outside the replaced table
    /// text. Account for UTF-16 changes when the writing destination follows it.
    func tableDocumentSelection(at caret: Int, after edit: MarkdownBlockEdit?) -> NSRange {
        guard let edit, caret > edit.replacementRange.location, caret >= NSMaxRange(edit.replacementRange) else {
            return NSRange(location: caret, length: 0)
        }
        let delta = edit.replacementString.utf16.count - edit.replacementRange.length
        return NSRange(location: caret + delta, length: 0)
    }

    func tableCellSourceEdit(at carrier: Int, row: Int, column: Int, draft: String, quotedSourceRange: NSRange?) -> MarkdownBlockEdit? {
        guard let container = markdownContainer else { return nil }
        return editRenderedTable(at: carrier, quotedSourceRange: quotedSourceRange) { text, caret in
            MarkdownTableEditor.setCellTextEdit(text: text, selectedRange: caret, row: row, column: column,
                                                newText: draft, syntaxOptions: container.syntaxOptions)
        }
    }

    /// Publish the draft and the paragraph as a single native source change.
    /// The suffix between the edited cell and EOF keeps its authored spelling.
    func commitTableCellAndParagraph(_ context: TableCellEditContext, draft: String, paragraph: MarkdownBlockEdit) {
        guard let container = markdownContainer,
              let table = frozenTableBlock(containing: context.carrierLocation) else { return }
        let cell = tableCellSourceEdit(at: context.carrierLocation, row: context.sourceRow, column: context.column,
                                       draft: draft, quotedSourceRange: context.quotedSourceRange)
        if cell == nil, paragraph.replacementString.isEmpty {
            setSelectedRange(paragraph.selectedRangeAfterEdit)
            return
        }

        let end = paragraph.replacementRange.location
        let start = cell?.replacementRange.location ?? end
        let suffixStart = cell.map { NSMaxRange($0.replacementRange) } ?? end
        guard suffixStart <= end else { return }
        let suffix = (string as NSString).substring(with: NSRange(location: suffixStart, length: end - suffixStart))
        let replacement = (cell?.replacementString ?? "") + suffix + paragraph.replacementString
        let selection = NSRange(location: start + replacement.utf16.count, length: 0)
        let preceding = editableCaretBesideFrozenTable(table, forward: false).flatMap { $0 < table.location ? $0 : nil }
        let undoCaret = preceding ?? (paragraph.replacementString.isEmpty ? end : nil)
        // A whole-grid selection clears any partial source reveal left by
        // native Undo before the cell field takes focus again.
        let before = undoCaret.map { NSRange(location: $0, length: 0) } ?? table
        let manager = undoManager
        manager?.beginUndoGrouping()
        container.apply(replacementString: replacement,
                        replacementRange: NSRange(location: start, length: end - start),
                        selectedRangeAfterEdit: selection, actionName: "Edit Table Cell", preservesScrollOrigin: true)
        container.registerStructuredSelectionUndo(from: [NSValue(range: before)], to: [NSValue(range: selection)],
                                                  restoringTableCell: undoCaret == nil ? context : nil)
        manager?.endUndoGrouping()
        container.applyMarkdownRendering(preservingSelection: true)
    }

    func quoteTableRange(at carrierLocation: Int) -> NSRange? {
        guard let table = frozenTableBlock(containing: carrierLocation),
              MarkdownBlockquote.markerRun(atLineStart: table.location, in: string as NSString).depth > 0 else { return nil }
        return table
    }

    func resumeEditingQuotedTable(at location: Int) {
        guard let table = quoteTableRange(at: location),
              let rendered = renderedGrid(in: table),
              let cell = MarkdownTableEditor.quotedTableDisplayCell(text: string, tableRange: table, caret: location) else { return }
        moveCellEditor(toDisplayRow: cell.row, displayColumn: cell.column,
                       carrierLocation: rendered.carrierRange.location, caretAtStart: true)
    }

    func makeRenderedTableCellEdit(
        _ context: TableCellEditContext,
        using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        editRenderedTable(at: context.carrierLocation) { text, carrier in
            guard let cell = MarkdownTableEditor.cellCursorLocation(
                text: text, containing: carrier.location, row: context.sourceRow, column: context.column
            ) else { return nil }
            return makeEdit(text, NSRange(location: cell, length: 0))
        }
    }

    /// Find the drawn geometry from its source block. Quoted grids carry the
    /// image after the quote prefix, and a glyph lookup at the margin can see
    /// only the collapsed source rows.
    func renderedGrid(in table: NSRange) -> (carrierRange: NSRange, rect: NSRect, glyph: MarkdownBlockImageGlyph)? {
        guard let textStorage else { return nil }
        let firstLine = (textStorage.string as NSString).lineRange(for: NSRange(location: table.location, length: 0))
        let header = NSIntersectionRange(firstLine, table)
        var result: (carrierRange: NSRange, rect: NSRect, glyph: MarkdownBlockImageGlyph)?
        textStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: header) { value, carrier, stop in
            guard let glyph = value as? MarkdownBlockImageGlyph, glyph.tableLayout != nil,
                  let rect = blockImageGlyphDrawRect(forCarrierAt: carrier.location)?.rect, !rect.isEmpty else { return }
            result = (carrier, rect, glyph)
            stop.pointee = true
        }
        return result
    }

    func renderedTableCarrierBeside(_ point: NSPoint) -> Int? {
        guard hasCurrentTableGridSource else { return nil }
        let location = characterIndexForInsertion(at: point)
        guard let table = frozenTableBlock(containing: location), NSLocationInRange(location, table),
              let grid = renderedGrid(in: table), (grid.rect.minY..<grid.rect.maxY).contains(point.y),
              !grid.rect.contains(point) else { return nil }
        return grid.carrierRange.location
    }

    /// Once native mouse tracking has finished, redirect a caret beside a grid
    /// out of its hidden source. A range drag keeps the selection AppKit made.
    func finishTableMarginClick(at point: NSPoint, carrierLocation: Int, clickCount: Int) {
        guard selectedRange().length == 0,
              let table = frozenTableBlock(containing: carrierLocation),
              let grid = blockImageGlyphDrawRect(forCarrierAt: carrierLocation)?.rect else { return }
        if let caret = editableCaretBesideFrozenTable(table, forward: point.y >= grid.midY) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: caret, length: 0))
            return
        }
        // A grid with no nearby paragraph has insertion points in its edge cells.
        let nearestCellPoint = NSPoint(
            x: min(max(point.x, grid.minX), grid.maxX.nextDown),
            y: min(max(point.y, grid.minY), grid.maxY.nextDown)
        )
        _ = handleTableCellClick(at: nearestCellPoint, clickCount: clickCount)
    }
}
