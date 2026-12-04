import AppKit

extension MarkdownTextView {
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
        // A grid with no nearby paragraph has insertion points in its edge
        // cells. Quoted tables use the same source editor as a grid click.
        let nearestCellPoint = NSPoint(
            x: min(max(point.x, grid.minX), grid.maxX.nextDown),
            y: min(max(point.y, grid.minY), grid.maxY.nextDown)
        )
        if tableGrid(forCarrierAt: carrierLocation, gridRect: grid) == nil {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: carrierLocation, length: 0))
            markdownContainer?.applyMarkdownRendering(preservingSelection: true)
        } else {
            _ = handleTableCellClick(at: nearestCellPoint, clickCount: clickCount)
        }
    }
}
