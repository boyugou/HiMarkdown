import AppKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextView {
    /// Maps a click on a concealed table's rendered grid to a single cell and
    /// opens an in-place editor over it, so a cell is edited directly in the
    /// rendered view instead of dropping the whole table into raw pipe source.
    /// Returns true when the click landed on a grid cell (and was handled).
    ///
    func handleTableCellClick(at point: NSPoint, clickCount: Int = 1) -> Bool {
        guard let context = tableCellEditContext(at: point, refreshingStaleGrid: true) else { return false }
        let scrollView = enclosingScrollView
        let origin = scrollView?.contentView.bounds.origin
        defer {
            // Native selection and resigning the previous field can scroll
            // before the new field is installed on the next run loop turn.
            if let scrollView, let origin, scrollView.contentView.bounds.origin != origin {
                scrollView.contentView.scroll(to: origin)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
        if let field = activeTableCellField, let current = field.editContext,
           current.carrierLocation == context.carrierLocation,
           current.displayRow == context.displayRow, current.column == context.column {
            field.placeCaret(forFocusPoint: point, in: self, clickCount: clickCount)
        } else {
            let carrier = context.carrierLocation
            let caret = blockImageGlyphDrawRect(forCarrierAt: carrier).flatMap { entry in
                tableGridGlyph(at: carrier)?.tableCellEditingOffset(
                    at: point, in: entry.rect, row: context.displayRow, column: context.column
                )
            }
            beginTableCellEditing(context, focusPoint: point, editingOffset: caret, clickCount: clickCount)
        }
        return true
    }

    /// Uses the geometry carried by the drawn grid to resolve the clicked cell.
    func tableCellEditContext(at point: NSPoint, refreshingStaleGrid: Bool = false) -> TableCellEditContext? {
        guard textStorage?.editedMask.contains(.editedCharacters) != true else { return nil }
        let hitRect = NSRect(
            x: textContainerOrigin.x,
            y: point.y,
            width: max(1, textContainer?.size.width ?? bounds.width),
            height: 1
        )
        for entry in blockImageGlyphDrawRects(in: hitRect) where entry.rect.contains(point) {
            guard let resolved = tableGrid(forCarrierAt: entry.carrierRange.location, gridRect: entry.rect) else {
                return nil
            }
            if !hasCurrentTableGridSource {
                // Only a click on an old grid can force a render. Re-hit the
                // new frame before opening an editor for its source.
                guard refreshingStaleGrid else { return nil }
                markdownContainer?.applyMarkdownRendering(preservingSelection: true)
                guard hasCurrentTableGridSource else { return nil }
                // Replacing render attributes invalidates TextKit's layout.
                // Lay out this carrier before asking which glyphs occupy y.
                if let textStorage, NSMaxRange(entry.carrierRange) <= textStorage.length {
                    layoutManager?.ensureLayout(forCharacterRange: entry.carrierRange)
                }
                return tableCellEditContext(at: point)
            }
            guard let cell = resolved.layout.cell(at: point, in: entry.rect) else { return nil }
            return tableCellContext(entry: entry, resolved: resolved, displayRow: cell.row, displayColumn: cell.column)
        }
        return nil
    }

    /// Builds the edit context for a specific display cell of the table whose
    /// carrier glyph is at `carrierLocation`. Shared by click hit-testing and
    /// Tab/Shift-Tab navigation so both place the field from the same geometry.
    func makeTableCellContext(carrierLocation: Int, displayRow: Int, displayColumn: Int) -> TableCellEditContext? {
        guard hasCurrentTableGridSource,
              let entry = blockImageGlyphDrawRect(forCarrierAt: carrierLocation),
              let resolved = tableGrid(forCarrierAt: carrierLocation, gridRect: entry.rect) else { return nil }
        return tableCellContext(entry: entry, resolved: resolved, displayRow: displayRow, displayColumn: displayColumn)
    }

    func tableCellContext(
        entry: (carrierRange: NSRange, rect: NSRect),
        resolved: ResolvedTableGrid,
        displayRow: Int,
        displayColumn: Int
    ) -> TableCellEditContext? {
        guard let placement = tableCellPlacement(
            in: entry.rect,
            layout: resolved.layout,
            row: displayRow,
            column: displayColumn
        ) else { return nil }
        let table = resolved.table
        let sourceRow = MarkdownTableEditor.sourceRowIndex(forDisplayRow: displayRow, isHeaderless: table.isHeaderless)
        guard let sourceText = table.sourceText(row: sourceRow, column: displayColumn) else { return nil }
        let rawText = MarkdownTableModel.editingText(
            forSourceCell: sourceText,
            syntaxOptions: markdownContainer?.syntaxOptions ?? .default
        )
        return TableCellEditContext(
            carrierLocation: entry.carrierRange.location,
            sourceRow: sourceRow,
            column: displayColumn,
            displayRow: displayRow,
            columnCount: resolved.layout.columnCount,
            displayRowCount: resolved.layout.rowCount,
            cellFrame: placement.frame,
            initialText: rawText,
            cellScale: placement.scale,
            isHeader: !table.isHeaderless && displayRow == 0,
            alignment: resolved.layout.textAlignment(for: table.alignment(at: displayColumn)),
            tableStartsAtRight: resolved.layout.startsAtRight,
            horizontalPadding: resolved.layout.cellPadX,
            quotedSourceRange: quoteTableRange(at: entry.carrierRange.location)
        )
    }

    private func tableCellPlacement(
        in grid: NSRect,
        layout: MarkdownTableGridLayout,
        row: Int,
        column: Int
    ) -> (frame: NSRect, scale: CGFloat)? {
        guard !grid.isEmpty, let cell = layout.cellRect(row: row, column: column, in: grid) else { return nil }
        let scale = grid.width / layout.totalWidth
        // Cover the bordering grid lines using the same scale as painting.
        let horizontalBorder = layout.border * scale
        let verticalBorder = layout.border * grid.height / layout.totalHeight
        return (cell.insetBy(dx: -horizontalBorder, dy: -verticalBorder), scale)
    }

    /// Reuse the rendered grid's measurements and keep the original editing
    /// baseline. Relayout never needs to parse or decode the source cells.
    func relaidOutTableCell(_ context: TableCellEditContext) -> TableCellEditContext? {
        guard let grid = blockImageGlyphDrawRect(forCarrierAt: context.carrierLocation),
              let glyph = tableGridGlyph(at: context.carrierLocation), glyph.tableCells != nil,
              let layout = glyph.tableLayout,
              let placement = tableCellPlacement(
                  in: grid.rect,
                  layout: layout,
                  row: context.displayRow,
                  column: context.column
              ) else { return nil }
        var updated = context
        updated.cellFrame = placement.frame
        updated.cellScale = placement.scale
        updated.horizontalPadding = layout.cellPadX
        return updated
    }

    var hasCurrentTableGridSource: Bool {
        guard textStorage?.editedMask.contains(.editedCharacters) != true else { return false }
        guard let container = markdownContainer else { return true }
        return container.lastRenderedTextVersion == container.textVersion
    }

    private func tableGridGlyph(at carrierLocation: Int) -> MarkdownBlockImageGlyph? {
        guard let textStorage, carrierLocation >= 0, carrierLocation < textStorage.length else { return nil }
        return textStorage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: carrierLocation,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph
    }

    struct ResolvedTableGrid {
        let table: MarkdownBlockImageGlyph.TableCells
        let layout: MarkdownTableGridLayout
    }

    func tableGrid(forCarrierAt carrierLocation: Int, gridRect: NSRect) -> ResolvedTableGrid? {
        guard gridRect.width > 0, let glyph = tableGridGlyph(at: carrierLocation),
              let layout = glyph.tableLayout, let table = glyph.tableCells else { return nil }
        return ResolvedTableGrid(table: table, layout: layout)
    }

    /// Opens the in-place editor on a specific display cell, building its context
    /// from current layout. Used to start editing without a click — e.g. right
    /// after Insert Table, which seeds the first cell so the user can type the
    /// header immediately (a frozen grid would otherwise hide the inserted
    /// scaffold text under the rendered image). `selectAll` selects the cell's
    /// existing text on open, so typing replaces a placeholder in one keystroke.
    @discardableResult
    func openTableCellEditor(
        carrierLocation: Int,
        displayRow: Int,
        displayColumn: Int,
        selectAll: Bool = false
    ) -> Bool {
        guard let window else { return false }
        // Assistive clients may press the original virtual control again while
        // its native editor is open. Keep the live draft, selection and IME.
        if let field = activeTableCellField, let cell = field.editContext,
           cell.carrierLocation == carrierLocation, cell.displayRow == displayRow, cell.column == displayColumn {
            if field.currentEditor() == nil, !window.makeFirstResponder(field) { return false }
            if selectAll { field.currentEditor()?.selectAll(nil) }
            return true
        }
        if let layoutManager, let textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        guard let context = makeTableCellContext(
            carrierLocation: carrierLocation,
            displayRow: displayRow,
            displayColumn: displayColumn
        ) else { return false }
        beginTableCellEditing(context, selectAll: selectAll)
        return true
    }

    /// Opens an in-place editor over `context`'s cell. `focusPoint` (a click, in
    /// this text view's coordinates) places the caret near where the user
    /// clicked; nil (Tab/Shift-Tab navigation) lands the caret at the cell text's
    /// end. `selectAll` selects the existing text (used by Insert Table). The
    /// document's scroll origin is held across the focus handoff so focusing the
    /// overlay field doesn't yank the viewport.
    private func beginTableCellEditing(
        _ target: TableCellEditContext,
        focusPoint: NSPoint? = nil,
        editingOffset: Int? = nil,
        clickCount: Int = 1,
        selectAll: Bool = false,
        caretAtStart: Bool = false
    ) {
        var updatedCarrier: Int?
        if let field = activeTableCellField, let editing = field.editContext {
            let oldVersion = markdownContainer?.textVersion
            let oldLength = textStorage?.length ?? 0
            dismissTableCellEditor(commit: true)
            if markdownContainer?.textVersion != oldVersion {
                // A click identifies the visible cell before commit. Its new frame
                // and, for a later table, its source offset can both move.
                let delta = target.carrierLocation > editing.carrierLocation
                    ? (textStorage?.length ?? 0) - oldLength
                    : 0
                updatedCarrier = target.carrierLocation + delta
            }
        }
        // Install the field on the next runloop tick, after the current mouseDown
        // event finishes. Creating it and grabbing first responder synchronously
        // inside mouseDown races the field-editor focus handoff and tears the
        // field out before the user can type.
        scheduleTableCellOpen { [updatedCarrier] host in
            let context: TableCellEditContext
            if let updatedCarrier {
                guard let updated = host.makeTableCellContext(
                    carrierLocation: updatedCarrier,
                    displayRow: target.displayRow,
                    displayColumn: target.column
                ) else { return }
                context = updated
            } else {
                guard let updated = host.relaidOutTableCell(target) else { return }
                context = updated
            }
            let caretPoint = focusPoint.map { point in
                NSPoint(
                    x: point.x + context.cellFrame.minX - target.cellFrame.minX,
                    y: point.y + context.cellFrame.minY - target.cellFrame.minY
                )
            }
            host.installTableCellEditor(
                context,
                focusPoint: caretPoint,
                editingOffset: editingOffset,
                clickCount: clickCount,
                selectAll: selectAll,
                caretAtStart: caretAtStart
            )
        }
    }

    private func installTableCellEditor(
        _ context: TableCellEditContext,
        focusPoint: NSPoint?,
        editingOffset: Int? = nil,
        clickCount: Int,
        selectAll: Bool,
        caretAtStart: Bool,
        verticalArrival: TableCellVerticalArrival? = nil,
        restoresDocumentHistory: Bool = false
    ) {
        let scrollView = enclosingScrollView
        let preservedOrigin = scrollView?.contentView.bounds.origin
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: self, context: context)
        field.restoresDocumentHistory = restoresDocumentHistory
        addSubview(field)
        if window?.makeFirstResponder(field) == true, field.currentEditor() != nil {
            if selectedRanges.count > 1 || selectedRange().length > 0 {
                setSelectedRange(documentCaretBeforeTable(carrierLocation: context.carrierLocation))
            }
            markdownContainer?.editorFocusChanged?(.tableCell)
        }
        field.placeCaret(
            forFocusPoint: focusPoint,
            in: self,
            editingOffset: editingOffset,
            clickCount: clickCount,
            caretAtStart: caretAtStart
        )
        if selectAll { field.currentEditor()?.selectAll(nil) }
        if let container = markdownContainer {
            container.forceVisibleTextLayout()
            if container.focusMode {
                container.applyMarkdownRendering(preservingSelection: true)
            } else {
                container.refreshActiveTableCellLayout(previousSettings: container.renderSettings)
            }
        }
        if let verticalArrival { field.placeVerticalCaret(verticalArrival) }
        // Focus and its resulting layout can both scroll the document.
        // Restore the viewport after the handoff, then reveal an offscreen
        // keyboard destination by its insertion line.
        if let scrollView, let preservedOrigin, scrollView.contentView.bounds.origin != preservedOrigin {
            scrollView.contentView.scroll(to: preservedOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        if focusPoint == nil || scrollView?.documentVisibleRect.intersects(field.frame) == false {
            field.revealInsertionLine(in: self)
        } else {
            markdownContainer?.rememberTableCellViewport()
        }
        // Surface the structural toolbar for the grid being edited; the
        // caret stays outside the table, so the selection-driven path won't.
        updateTableToolbar()
    }

    /// Opens the editor on the adjacent cell in `navigation` (Tab forward,
    /// Shift-Tab backward), or appends/closes at the grid edge. The current cell
    /// is committed only when its text actually changed; an unchanged cell skips
    /// the commit (and its synchronous grid re-render) so pure traversal doesn't
    /// flicker. Finish keyboard focus transfer before the next key arrives.
    func navigateTableCellEditor(
        _ navigation: TableCellNavigation,
        isArrowKey: Bool = false,
        caretAtStart: Bool = false
    ) {
        guard let field = activeTableCellField, let context = field.editContext else { return }
        let next = context.adjacentCell(navigation)
        if isArrowKey, next == nil { return }
        guard let next else {
            if navigation == .forward {
                appendTableRowAndEdit(from: field, context: context)
            } else {
                finishTableCellKeyboardEditing(commit: true, towardFollowingText: false)
            }
            return
        }
        dismissTableCellEditor(commit: true)
        moveCellEditor(
            toDisplayRow: next.displayRow,
            displayColumn: next.displayColumn,
            carrierLocation: context.carrierLocation,
            caretAtStart: caretAtStart
        )
    }

    /// Opens the cell `rowDelta` rows away in the same column (Up = -1, Down = +1),
    /// or no-ops at the grid's top/bottom edge. Like the horizontal navigation, an
    /// unchanged cell skips the commit/re-render so traversal doesn't flicker.
    func navigateTableCellEditorToRow(_ arrival: TableCellVerticalArrival) {
        guard let context = activeTableCellField?.editContext else { return }
        let targetRow = context.displayRow + (arrival.forward ? 1 : -1)
        guard targetRow >= 0, targetRow < context.displayRowCount else { return }
        dismissTableCellEditor(commit: true)
        moveCellEditor(
            toDisplayRow: targetRow,
            displayColumn: context.column,
            carrierLocation: context.carrierLocation,
            caretAtStart: arrival.forward,
            verticalArrival: arrival
        )
    }

    /// Opens the cell editor on a target display cell after the active one was
    /// dismissed. Cell commits and row insertion have already rendered the grid.
    /// Keyboard navigation can take focus immediately, unlike a mouse-down handoff.
    func moveCellEditor(
        toDisplayRow displayRow: Int,
        displayColumn: Int,
        carrierLocation: Int,
        caretAtStart: Bool,
        verticalArrival: TableCellVerticalArrival? = nil,
        restoresDocumentHistory: Bool = false
    ) {
        guard window != nil,
              let context = makeTableCellContext(
                  carrierLocation: carrierLocation,
                  displayRow: displayRow,
                  displayColumn: displayColumn
              ) else { return }
        installTableCellEditor(
            context,
            focusPoint: nil,
            clickCount: 1,
            selectAll: false,
            caretAtStart: caretAtStart,
            verticalArrival: verticalArrival,
            restoresDocumentHistory: restoresDocumentHistory
        )
    }

    /// The active in-place cell editor, if any (a subview, so no stored state on
    /// the text view is needed).
    var activeTableCellField: MarkdownTableCellField? {
        subviews.first { $0 is MarkdownTableCellField } as? MarkdownTableCellField
    }

    func dismissTableCellEditor(
        commit: Bool,
        documentCaret: Int? = nil,
        paragraphAfterTable: MarkdownBlockEdit? = nil,
        materializesEmptyCell: Bool = false
    ) {
        cancelPendingTableCellOpen()
        guard let field = activeTableCellField else { return }
        if let documentCaret { setSelectedRange(NSRange(location: documentCaret, length: 0)) }
        if commit {
            field.commitEdit(
                documentCaret: documentCaret,
                paragraphAfterTable: paragraphAfterTable,
                materializesEmptyCell: materializesEmptyCell
            )
        } else {
            field.invalidateForForeignEdit()
        }
        field.reportPendingChanges(false)
        field.removeFromSuperview()
        markdownContainer?.editorFocusChanged?(window?.firstResponder === self ? .document : .elsewhere)
        markdownContainer?.scheduleMarkdownRendering(preservingSelection: true)
        // The field was holding the toolbar visible; re-evaluate now that the
        // caret-driven path applies again (closing a field doesn't itself change
        // the text view's selection, so nothing else would refresh it).
        updateTableToolbar()
    }

    /// Applies a committed cell edit through the structured-edit core. The caret
    /// is positioned at the carrier (inside the table) so the table parser
    /// resolves the right block.
    func applyTableCellEdit(
        carrierLocation: Int,
        sourceRow: Int,
        column: Int,
        newText: String,
        quotedSourceRange: NSRange? = nil,
        documentCaret: Int? = nil,
        materializesEmptyCell: Bool = false
    ) {
        guard let container = markdownContainer,
              let edit = tableCellSourceEdit(
                  at: carrierLocation,
                  row: sourceRow,
                  column: column,
                  draft: newText,
                  quotedSourceRange: quotedSourceRange,
                  materializesEmptyCell: materializesEmptyCell
              ) else { return }
        let caret = documentCaret ?? documentCaretBeforeTable(carrierLocation: carrierLocation).location
        let previousCaret = NSRange(location: caret, length: 0)
        let outsideTable = tableDocumentSelection(at: caret, after: edit)
        let activeCell = activeTableCellField?.editContext
        let historyCell = activeCell.flatMap { context in
            context.carrierLocation == carrierLocation && context.sourceRow == sourceRow && context.column == column
                ? context
                : nil
        }
        let before = MarkdownStructuredUndoSelection(
            tableCell: historyCell,
            documentCaret: previousCaret,
            source: string,
            missingCellLocation: edit.replacementRange.location
        )
        let originalLength = string.utf16.count
        // Keep the grid in place during the edit. A keyboard exit reveals the
        // final document caret after AppKit finishes the focus handoff.
        // Native undo selects the replaced source. Restore the editing cell
        // with a collapsed document caret as a fallback when it cannot open.
        let manager = undoManager
        manager?.beginUndoGrouping()
        container.apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: outsideTable,
            actionName: "Edit Table Cell",
            preservesScrollOrigin: true,
            // The cell edit keeps its line count,
            // so the edit is local: take the incremental reparse path instead of a
            // full-document reparse on every cell commit.
            rewritesExistingLinesInPlace: true
        )
        let after = MarkdownStructuredUndoSelection(
            tableCell: documentCaret == nil ? historyCell : nil,
            documentCaret: outsideTable,
            source: string,
            lengthChange: string.utf16.count - originalLength
        )
        container.registerStructuredSelectionUndo(from: before, to: after)
        manager?.endUndoGrouping()
        // Re-render synchronously rather than waiting for the debounced pass.
        // Changing the table content invalidates its rendered grid
        // glyph; if the next click (e.g. on another cell) arrives before the
        // debounce fires, its glyph hit-test finds nothing, falls through to the
        // default caret placement inside the table, and the table collapses to
        // raw pipe source. Rendering now reinstalls the grid glyph immediately so
        // the next click resolves to a cell and the grid stays concealed.
        if !container.sourceCodeMode { container.applyMarkdownRendering(preservingSelection: true) }
    }

    func visibleCaretLocationBeforeBlock(at blockLocation: Int) -> Int {
        let source = string as NSString
        var location = min(max(0, blockLocation), source.length)
        while location > 0 {
            let previous = source.character(at: location - 1)
            if previous == 0x0A || previous == 0x0D {
                location -= 1
            } else {
                break
            }
        }
        return location
    }
}
