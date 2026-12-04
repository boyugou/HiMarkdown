import AppKit

extension MarkdownTextView {
    /// Shows the contextual table toolbar floating just above the table the
    /// caret is in, or hides it when the caret leaves every table. Called on
    /// selection and text changes. The toolbar is a text-view subview, so it
    /// scrolls with the document.
    func updateTableToolbar() {
        let tableRange = activeTableRange
        if let tableRange, let storage = textStorage, (0..<storage.length).contains(tableRange.location),
           storage.attribute(.hiMarkdownLiteralTable, at: tableRange.location, effectiveRange: nil) != nil {
            // A search result needs all its lines unobstructed. Table menu
            // commands can still act on the exact source selection.
            tableToolbar?.isHidden = true
            markdownContainer?.updateTableContextAvailability(true)
            return
        }
        guard let layoutManager, let textContainer,
              let tableRange,
              let tableRect = activeTableScreenRect(for: tableRange, layoutManager: layoutManager, textContainer: textContainer) else {
            tableToolbar?.isHidden = true
            markdownContainer?.updateTableContextAvailability(false)
            return
        }
        markdownContainer?.updateTableContextAvailability(true)

        let toolbar = installedTableToolbar()
        let width = toolbar.fittingWidth()
        let height: CGFloat = 28
        // Right-aligned to the table's right edge, sitting just above its top.
        // `tableRect` is the real grid/source rect (not the carrier glyph's
        // oversized clear-font bounding rect, which ballooned and made the strip
        // appear detached) so the toolbar tracks the actual table. Source mode
        // reserves a gap above the first row (reserveActiveTableToolbarSpace).
        // Clamp into the text inset so it never hides under the title bar.
        let columnRight = textContainerOrigin.x + textContainer.size.width
        let tableRight = min(tableRect.maxX, columnRight)
        // The strip can use the page margin when the writing column is narrow.
        let preferredX = max(textContainerOrigin.x, tableRight - width)
        let viewport = visibleRect
        let x = max(viewport.minX, min(preferredX, viewport.maxX - width))
        // A table that opens the document can use the empty inset above its
        // header. This is inside the scroll view, so the toolbar scrolls out
        // with the grid and leaves the editable header exposed.
        let aboveY = tableRect.minY - height - 4
        let minimumY = tableRange.location == 0 ? bounds.minY : textContainerOrigin.y
        let y = aboveY >= minimumY ? aboveY : tableRect.minY + 4
        toolbar.frame = NSRect(x: x, y: y, width: width, height: height)
        toolbar.isHidden = false
    }

    /// The block-start location of the table the toolbar should attach to: the
    /// cell currently being edited in the rendered grid, or the table the caret
    /// is inside. Nil when neither applies.
    private var activeTableRange: NSRange? {
        if let context = activeTableCellField?.editContext {
            if let grid = tableGrid(forCarrierAt: context.carrierLocation, gridRect: context.cellFrame),
               !grid.table.containsSourceCell(row: context.sourceRow, column: context.column) {
                return nil
            }
            return markdownContainer?.tableContextRange(at: context.carrierLocation)
        }
        let selection = selectedRange()
        let caret = selection.location
        guard caret != NSNotFound else {
            return nil
        }
        if selection.length > 0, let grid = frozenTableBlock(containing: caret),
           NSIntersectionRange(grid, selection) == grid {
            return nil
        }
        return markdownContainer?.tableContextRange(at: caret)
    }

    /// The on-screen rect of the active table — the drawn grid rect when the
    /// table is concealed as an image, otherwise the laid-out source-block rect.
    /// Using the grid draw rect avoids anchoring to the carrier glyph's oversized
    /// clear font, whose bounding rect overflows the real grid.
    private func activeTableScreenRect(
        for tableRange: NSRange,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> NSRect? {
        if let grid = blockImageGlyphDrawRect(forCarrierAt: tableRange.location) {
            return grid.rect
        }
        if let quotedGrid = renderedGrid(in: tableRange) {
            return quotedGrid.rect
        }
        guard let glyphRange = renderableGlyphRange(forCharacterRange: tableRange) else { return nil }
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        return rect
    }

    private func installedTableToolbar() -> MarkdownTableToolbar {
        if let existing = tableToolbar { return existing }
        let toolbar = MarkdownTableToolbar(frame: .zero)
        addSubview(toolbar)
        tableToolbar = toolbar
        return toolbar
    }
}
