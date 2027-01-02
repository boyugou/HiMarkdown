import AppKit

extension MarkdownTextView {
    /// Shows table actions in the top inset or beside the active table.
    /// Hides the toolbar when the caret leaves the table. Called on
    /// selection and text changes. The toolbar is a text-view subview, so it
    /// scrolls with the document.
    func updateTableToolbar() {
        let tableRange = activeTableRange
        if let tableRange, let storage = textStorage, (0..<storage.length).contains(tableRange.location),
           storage.attribute(.hiMarkdownLiteralTable, at: tableRange.location, effectiveRange: nil) != nil {
            // A search result needs all its lines unobstructed. Table menu
            // commands can still act on the exact source selection.
            tableToolbar?.clearAnchor()
            markdownContainer?.updateTableContextAvailability(true)
            return
        }
        guard let layoutManager, let textContainer,
              let tableRange,
              let tableRect = activeTableScreenRect(
                  for: tableRange,
                  layoutManager: layoutManager,
                  textContainer: textContainer
              ) else {
            tableToolbar?.clearAnchor()
            markdownContainer?.updateTableContextAvailability(false)
            return
        }
        markdownContainer?.updateTableContextAvailability(true)

        let toolbar = installedTableToolbar()
        if let palette = markdownContainer?.renderSettings.palette { toolbar.updatePalette(palette) }
        let anchor = MarkdownTableToolbar.Anchor(
            table: tableRect,
            textColumnRight: textContainerOrigin.x + textContainer.size.width,
            activeRow: activeTableCellField?.frame ?? sourceTableRowRect(layoutManager: layoutManager),
            topInsetStart: tableRange.location == 0 ? bounds.minY : nil
        )
        toolbar.position(anchor: anchor, within: visibleRect.isEmpty ? bounds : visibleRect)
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
        if let grid = frozenTableBlock(containing: caret) {
            if selection.length == 0 {
                if caret == grid.location || caret == NSMaxRange(grid) { return nil }
            } else if NSIntersectionRange(grid, selection) == grid {
                return nil
            }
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

    private func sourceTableRowRect(layoutManager: NSLayoutManager) -> NSRect? {
        guard markdownContainer?.sourceCodeMode == true,
              let range = renderableGlyphRange(forCharacterRange: NSRange(
                  location: selectedRange().location,
                  length: 1
              ))
        else { return nil }
        return layoutManager.lineFragmentUsedRect(forGlyphAt: range.location, effectiveRange: nil)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    private func installedTableToolbar() -> MarkdownTableToolbar {
        if let existing = tableToolbar { return existing }
        let toolbar = MarkdownTableToolbar(frame: .zero)
        addSubview(toolbar)
        tableToolbar = toolbar
        return toolbar
    }
}
