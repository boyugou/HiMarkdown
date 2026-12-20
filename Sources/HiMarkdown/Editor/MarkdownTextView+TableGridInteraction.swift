import AppKit

extension MarkdownTextView {
    /// The native cell field owns focus while the document selection stays outside the grid.
    func focusedTableCarrier(for field: MarkdownTableCellField?) -> Int? {
        guard let field, let editor = field.currentEditor(), window?.firstResponder === editor else { return nil }
        return field.editContext?.carrierLocation
    }

    /// Use the grid's block range as the authority for quoted rows. The table
    /// commands operate on the row bodies and keep the surrounding markers.
    func editRenderedTable(
        at carrierLocation: Int,
        quotedSourceRange: NSRange? = nil,
        using makeEdit: (String, NSRange) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        if let table = quotedSourceRange ?? quoteTableRange(at: carrierLocation) {
            return MarkdownTableEditor.editQuotedTable(
                text: string,
                tableRange: table,
                caret: carrierLocation,
                using: makeEdit
            )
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

    func tableCellSourceEdit(
        at carrier: Int,
        row: Int,
        column: Int,
        draft: String,
        quotedSourceRange: NSRange?,
        materializesEmptyCell: Bool = false
    ) -> MarkdownBlockEdit? {
        guard let container = markdownContainer else { return nil }
        return editRenderedTable(at: carrier, quotedSourceRange: quotedSourceRange) { text, caret in
            MarkdownTableEditor.setCellTextEdit(
                text: text,
                selectedRange: caret,
                row: row,
                column: column,
                newText: draft,
                syntaxOptions: container.syntaxOptions,
                materializesEmptyCell: materializesEmptyCell
            )
        }
    }

    func writingCaretBesideTable(_ table: NSRange, forward: Bool) -> Int? {
        guard hasCurrentTableGridSource, let storage = textStorage,
              let container = markdownContainer, let blocks = container.lastRenderedReparseBlocks,
              let index = container.lastRenderedBlockIndex else { return nil }
        return MarkdownTableEditor.writingCaret(
            beside: table,
            forward: forward,
            in: storage,
            orderedBlocks: blocks,
            blockIndex: index
        )
    }

    /// Publish the draft and the paragraph as a single native source change.
    /// The text between the cell and the paragraph keeps its authored spelling.
    func commitTableCellAndParagraph(_ context: TableCellEditContext, draft: String, paragraph: MarkdownBlockEdit) {
        guard let container = markdownContainer,
              let table = frozenTableBlock(containing: context.carrierLocation) else { return }
        let cell = tableCellSourceEdit(
            at: context.carrierLocation,
            row: context.sourceRow,
            column: context.column,
            draft: draft,
            quotedSourceRange: context.quotedSourceRange
        )
        if cell == nil, paragraph.replacementString.isEmpty {
            setSelectedRange(paragraph.selectedRangeAfterEdit)
            return
        }

        guard let edit = MarkdownTableEditor.finishTableEdit(in: string as NSString, cell: cell, inserting: paragraph)
        else { return }
        let selection = edit.selectedRangeAfterEdit
        let undoCaret = writingCaretBesideTable(table, forward: false)
            ?? (paragraph.replacementString.isEmpty ? paragraph.selectedRangeAfterEdit.location : nil)
        // Undo can reopen the cell when the document has focus. Keep the
        // background selection collapsed even when reopening is unavailable.
        let before = NSRange(location: undoCaret ?? NSMaxRange(table), length: 0)
        let history = MarkdownStructuredUndoSelection(
            tableCell: cell != nil || undoCaret == nil ? context : nil,
            documentCaret: before,
            source: string
        )
        let manager = undoManager
        manager?.beginUndoGrouping()
        container.apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: selection,
            actionName: "Edit Table Cell",
            preservesScrollOrigin: true
        )
        container.registerStructuredSelectionUndo(
            from: history,
            to: MarkdownStructuredUndoSelection(ranges: [NSValue(range: selection)], tableCell: nil)
        )
        manager?.endUndoGrouping()
        container.applyMarkdownRendering(preservingSelection: true)
    }

    func quoteTableRange(at carrierLocation: Int) -> NSRange? {
        guard let table = frozenTableBlock(containing: carrierLocation),
              MarkdownBlockquote.markerRun(atLineStart: table.location, in: string as NSString).depth > 0
        else { return nil }
        return table
    }

    func resumeEditingQuotedTable(at location: Int) {
        guard let table = quoteTableRange(at: location),
              let rendered = renderedGrid(in: table),
              let cell = MarkdownTableEditor.quotedTableDisplayCell(text: string, tableRange: table, caret: location)
        else { return }
        moveCellEditor(
            toDisplayRow: cell.row,
            displayColumn: cell.column,
            carrierLocation: rendered.carrierRange.location,
            caretAtStart: true
        )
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
                  let rect = blockImageGlyphDrawRect(forCarrierAt: carrier.location)?.rect,
                  !rect.isEmpty else { return }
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
