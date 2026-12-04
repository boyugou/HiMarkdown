import AppKit
import MarkdownCore

extension MarkdownTextView {
    /// Maps a click on a concealed table's rendered grid to a single cell and
    /// opens an in-place editor over it, so a cell is edited directly in the
    /// rendered view instead of dropping the whole table into raw pipe source.
    /// Returns true when the click landed on a grid cell (and was handled).
    ///
    func handleTableCellClick(at point: NSPoint, clickCount: Int = 1) -> Bool {
        guard let context = tableCellEditContext(at: point, refreshingStaleGrid: true) else { return false }
        if let field = activeTableCellField, let current = field.editContext,
           current.carrierLocation == context.carrierLocation,
           current.displayRow == context.displayRow, current.column == context.column {
            field.placeCaret(forFocusPoint: point, in: self, clickCount: clickCount)
        } else {
            beginTableCellEditing(context, focusPoint: point, clickCount: clickCount)
        }
        return true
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
        if tableGridGlyph(at: carrierLocation)?.tableCells == nil {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: carrierLocation, length: 0))
            markdownContainer?.applyMarkdownRendering(preservingSelection: true)
        } else {
            _ = handleTableCellClick(at: nearestCellPoint, clickCount: clickCount)
        }
    }

    /// Uses the geometry carried by the drawn grid to resolve the clicked cell.
    func tableCellEditContext(at point: NSPoint, refreshingStaleGrid: Bool = false) -> TableCellEditContext? {
        guard textStorage?.editedMask.contains(.editedCharacters) != true else { return nil }
        let hitRect = NSRect(x: textContainerOrigin.x, y: point.y, width: max(1, textContainer?.size.width ?? bounds.width), height: 1)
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
            let scale = entry.rect.width / max(1, resolved.layout.totalWidth)
            // Clamp the click into the grid interior so a click on the table
            // image's edge (its border, or the bottom row's last pixel) still
            // resolves to a cell. Otherwise an edge click misses every row/column,
            // `tableCellEditContext` returns nil, and the click falls through to
            // the block-image handler — which seeds a caret inside the table and
            // reverts the whole grid to pipe source.
            let nativePoint = NSPoint(
                x: min(max(0, (point.x - entry.rect.minX) / scale), max(0, resolved.layout.totalWidth - 1)),
                y: min(max(0, (point.y - entry.rect.minY) / scale), max(0, resolved.layout.totalHeight - 1))
            )
            guard let cell = resolved.layout.cell(at: nativePoint) else { return nil }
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

    func tableCellContext(entry: (carrierRange: NSRange, rect: NSRect),
                                  resolved: ResolvedTableGrid,
                                  displayRow: Int, displayColumn: Int) -> TableCellEditContext? {
        guard let placement = tableCellPlacement(in: entry.rect, layout: resolved.layout, row: displayRow, column: displayColumn) else { return nil }
        let table = resolved.table
        let sourceRow = MarkdownTableEditor.sourceRowIndex(forDisplayRow: displayRow, isHeaderless: table.isHeaderless)
        guard let sourceText = table.sourceText(row: sourceRow, column: displayColumn) else { return nil }
        let rawText = MarkdownTableModel.editingText(forSourceCell: sourceText,
                                                     syntaxOptions: markdownContainer?.syntaxOptions ?? .default)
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
            alignment: table.alignment(at: displayColumn)
        )
    }

    private func tableCellPlacement(in grid: NSRect, layout: MarkdownTableGridLayout, row: Int, column: Int) -> (frame: NSRect, scale: CGFloat)? {
        guard grid.width > 0, let cell = layout.cellRect(row: row, column: column) else { return nil }
        let scale = grid.width / max(1, layout.totalWidth)
        // Cover the bordering grid lines. The field adds the same border to
        // its text inset, so the glyphs stay aligned with the drawn cell.
        let border = layout.border * scale
        let frame = NSRect(x: grid.minX + cell.minX * scale - border, y: grid.minY + cell.minY * scale - border,
                           width: cell.width * scale + 2 * border, height: cell.height * scale + 2 * border)
        return (frame, scale)
    }

    /// Reuse the rendered grid's measurements and keep the original editing
    /// baseline. Relayout never needs to parse or decode the source cells.
    func relaidOutTableCell(_ context: TableCellEditContext) -> TableCellEditContext? {
        guard let grid = blockImageGlyphDrawRect(forCarrierAt: context.carrierLocation),
              let glyph = tableGridGlyph(at: context.carrierLocation), glyph.tableCells != nil, let layout = glyph.tableLayout,
              let placement = tableCellPlacement(in: grid.rect, layout: layout, row: context.displayRow, column: context.column) else { return nil }
        var updated = context
        updated.cellFrame = placement.frame
        updated.cellScale = placement.scale
        return updated
    }

    var hasCurrentTableGridSource: Bool {
        guard textStorage?.editedMask.contains(.editedCharacters) != true else { return false }
        guard let container = markdownContainer else { return true }
        return container.lastRenderedTextVersion == container.textVersion
    }

    private func tableGridGlyph(at carrierLocation: Int) -> MarkdownBlockImageGlyph? {
        guard let textStorage, carrierLocation >= 0, carrierLocation < textStorage.length else { return nil }
        return textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLocation, effectiveRange: nil) as? MarkdownBlockImageGlyph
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
    func openTableCellEditor(carrierLocation: Int, displayRow: Int, displayColumn: Int, selectAll: Bool = false) -> Bool {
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
    private func beginTableCellEditing(_ target: TableCellEditContext, focusPoint: NSPoint? = nil, clickCount: Int = 1, selectAll: Bool = false, caretAtStart: Bool = false) {
        var updatedCarrier: Int?
        if let field = activeTableCellField, let editing = field.editContext {
            let oldVersion = markdownContainer?.textVersion
            let oldLength = textStorage?.length ?? 0
            dismissTableCellEditor(commit: true)
            if markdownContainer?.textVersion != oldVersion {
                // A click identifies the visible cell before commit. Its new frame
                // and, for a later table, its source offset can both move.
                let delta = target.carrierLocation > editing.carrierLocation ? (textStorage?.length ?? 0) - oldLength : 0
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
                guard let updated = host.makeTableCellContext(carrierLocation: updatedCarrier,
                                                              displayRow: target.displayRow, displayColumn: target.column) else { return }
                context = updated
            } else {
                guard let updated = host.relaidOutTableCell(target) else { return }
                context = updated
            }
            let caretPoint = focusPoint.map { point in
                NSPoint(x: point.x + context.cellFrame.minX - target.cellFrame.minX,
                        y: point.y + context.cellFrame.minY - target.cellFrame.minY)
            }
            host.installTableCellEditor(context, focusPoint: caretPoint, clickCount: clickCount, selectAll: selectAll, caretAtStart: caretAtStart)
        }
    }

    private func installTableCellEditor(_ context: TableCellEditContext, focusPoint: NSPoint?, clickCount: Int, selectAll: Bool, caretAtStart: Bool) {
        let scrollView = enclosingScrollView
        let preservedOrigin = scrollView?.contentView.bounds.origin
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: self, context: context)
        addSubview(field)
        if window?.makeFirstResponder(field) == true, field.currentEditor() != nil {
            if selectedRanges.count > 1 || selectedRange().length > 0 {
                let caret = visibleCaretLocationBeforeBlock(at: context.carrierLocation)
                setSelectedRange(NSRange(location: caret, length: 0))
            }
            markdownContainer?.editorFocusChanged?(.tableCell)
        }
        field.placeCaret(forFocusPoint: focusPoint, in: self, clickCount: clickCount, caretAtStart: caretAtStart)
        if selectAll { field.currentEditor()?.selectAll(nil) }
        if let container = markdownContainer {
            container.forceVisibleTextLayout()
            container.refreshActiveTableCellLayout(previousSettings: container.renderSettings)
        }
        // Focus and its resulting layout can both scroll the document.
        // Restore the viewport after the handoff, then reveal an offscreen
        // keyboard destination by its insertion line.
        if let scrollView, let preservedOrigin, scrollView.contentView.bounds.origin != preservedOrigin {
            scrollView.contentView.scroll(to: preservedOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        if focusPoint == nil || !visibleRect.intersects(field.frame) {
            field.revealInsertionLine(in: self)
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
    func navigateTableCellEditor(_ navigation: TableCellNavigation, isArrowKey: Bool = false, caretAtStart: Bool = false) {
        guard let context = activeTableCellField?.editContext else { return }
        let next = context.adjacentCell(navigation)
        if isArrowKey, next == nil { return }
        guard let next else {
            if navigation == .forward {
                dismissTableCellEditor(commit: true)
                appendTableRowAndEdit(context: context)
            } else {
                finishTableCellKeyboardEditing(commit: true)
            }
            return
        }
        dismissTableCellEditor(commit: true)
        moveCellEditor(toDisplayRow: next.displayRow, displayColumn: next.displayColumn, carrierLocation: context.carrierLocation, caretAtStart: caretAtStart)
    }

    /// Opens the cell `rowDelta` rows away in the same column (Up = -1, Down = +1),
    /// or no-ops at the grid's top/bottom edge. Like the horizontal navigation, an
    /// unchanged cell skips the commit/re-render so traversal doesn't flicker.
    func navigateTableCellEditorToRow(rowDelta: Int) {
        guard let context = activeTableCellField?.editContext else { return }
        let targetRow = context.displayRow + rowDelta
        guard targetRow >= 0, targetRow < context.displayRowCount else { return }
        dismissTableCellEditor(commit: true)
        moveCellEditor(toDisplayRow: targetRow, displayColumn: context.column, carrierLocation: context.carrierLocation, caretAtStart: true)
    }

    /// Opens the cell editor on a target display cell after the active one was
    /// dismissed. Cell commits and row insertion have already rendered the grid.
    /// Keyboard navigation can take focus immediately, unlike a mouse-down handoff.
    private func moveCellEditor(toDisplayRow displayRow: Int, displayColumn: Int, carrierLocation: Int, caretAtStart: Bool) {
        guard window != nil,
              let context = makeTableCellContext(carrierLocation: carrierLocation, displayRow: displayRow, displayColumn: displayColumn) else { return }
        installTableCellEditor(context, focusPoint: nil, clickCount: 1, selectAll: false, caretAtStart: caretAtStart)
    }

    /// Appends an empty row below the table's last row and opens its first cell
    /// for editing. Used when Tab advances past the grid's last cell. The current
    /// cell has already been committed by the caller, so the source reflects the
    /// just-typed text; the new row is inserted below the committed last row.
    private func appendTableRowAndEdit(context: TableCellEditContext) {
        guard let container = markdownContainer,
              let location = MarkdownTableEditor.cellCursorLocation(
                  text: string,
                  containing: context.carrierLocation,
                  row: context.sourceRow,
                  column: context.column
              ),
              let edit = MarkdownTableEditor.insertRowEdit(
                  text: string,
                  selectedRange: NSRange(location: location, length: 0),
                  below: true
              ) else {
            return
        }
        // Keep the caret outside the table and hold the viewport, mirroring a
        // committed cell edit, then re-render synchronously so the new row's
        // grid cell exists before the field editor opens over it.
        let outsideTable = NSRange(location: visibleCaretLocationBeforeBlock(at: edit.replacementRange.location), length: 0)
        container.apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: outsideTable,
            actionName: "Insert Row",
            preservesScrollOrigin: true
        )
        container.applyMarkdownRendering(preservingSelection: true)
        // The appended row is one display row past the old grid's last row.
        moveCellEditor(toDisplayRow: context.displayRowCount, displayColumn: 0,
                       carrierLocation: context.carrierLocation, caretAtStart: false)
    }

    /// The active in-place cell editor, if any (a subview, so no stored state on
    /// the text view is needed).
    var activeTableCellField: MarkdownTableCellField? {
        subviews.first { $0 is MarkdownTableCellField } as? MarkdownTableCellField
    }

    func dismissTableCellEditor(commit: Bool) {
        cancelPendingTableCellOpen()
        guard let field = activeTableCellField else { return }
        if commit { field.commitEdit() } else { field.invalidateForForeignEdit() }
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
    func applyTableCellEdit(carrierLocation: Int, sourceRow: Int, column: Int, newText: String) {
        guard let container = markdownContainer,
              let edit = MarkdownTableEditor.setCellTextEdit(
                  text: string,
                  selectedRange: NSRange(location: carrierLocation, length: 0),
                  row: sourceRow,
                  column: column,
                  newText: newText, syntaxOptions: container.syntaxOptions
              ) else {
            return
        }
        // Land the caret before the table rather than inside it (where
        // `setCellTextEdit` leaves it): a caret inside the table reveals its raw
        // source, which would defeat editing-in-the-rendered-grid. If the table
        // follows a paragraph separator blank, land at the previous paragraph's
        // visible end instead of inside that hidden separator.
        let outsideTable = NSRange(location: visibleCaretLocationBeforeBlock(at: carrierLocation), length: 0)
        // Pin the scroll origin: the post-edit caret lands just before the table
        // block, which is not necessarily where the user is looking, and both
        // `insertText` and `setSelectedRange` scroll their target into view. For
        // a table low in a long document that yanks the viewport away. Holding
        // the origin keeps the grid where the user left it.
        // Native text undo selects the replaced source range. Keep a
        // document caret on both undo and redo so the next key cannot erase it.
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
        let caret = [NSValue(range: outsideTable)]
        container.registerStructuredSelectionUndo(from: caret, to: caret)
        manager?.endUndoGrouping()
        // Re-render synchronously rather than waiting for the debounced pass.
        // Changing the table content invalidates its rendered grid
        // glyph; if the next click (e.g. on another cell) arrives before the
        // debounce fires, its glyph hit-test finds nothing, falls through to the
        // default caret placement inside the table, and the table collapses to
        // raw pipe source. Rendering now reinstalls the grid glyph immediately so
        // the next click resolves to a cell and the grid stays concealed.
        container.applyMarkdownRendering(preservingSelection: true)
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

/// Direction for moving the in-place table cell editor to a neighboring cell.
enum TableCellNavigation {
    case forward   // Tab: next column, wrapping to the next row's first column
    case backward  // Shift-Tab: previous column, wrapping to the prior row's last
}

/// Carries the resolved target of an in-place table cell edit.
struct TableCellEditContext {
    let carrierLocation: Int
    /// Row index into `TableBlock.cells` (separator row included at index 1).
    let sourceRow: Int
    /// Column index (shared by source and display — only the separator row is
    /// dropped from the grid, never a column).
    let column: Int
    /// Row index in the drawn grid (header = 0, separator dropped).
    let displayRow: Int
    let columnCount: Int
    let displayRowCount: Int
    var cellFrame: NSRect
    let initialText: String
    /// The grid image's on-screen scale (drawn width / native width). The field
    /// matches the grid's visual text size by scaling the body font by this, so
    /// the cell text doesn't jump in size when the editor opens over it.
    var cellScale: CGFloat
    /// Whether this is the header row, so the field matches the grid's header
    /// weight (semibold) rather than the body weight.
    let isHeader: Bool
    /// The column's alignment (from the separator row's colon markers), so the
    /// field's text alignment matches the grid image it's overlaid on.
    let alignment: MarkdownColumnAlignment

    /// The display (row, column) of the neighbor in `navigation`, or nil at the
    /// grid's edge. Column/row counts are stable across a cell-text edit (only
    /// the text changes), so these bounds stay valid after a commit.
    func adjacentCell(_ navigation: TableCellNavigation) -> (displayRow: Int, displayColumn: Int)? {
        switch navigation {
        case .forward:
            var row = displayRow, col = column + 1
            if col >= columnCount { col = 0; row += 1 }
            return row < displayRowCount ? (row, col) : nil
        case .backward:
            var row = displayRow, col = column - 1
            if col < 0 { col = columnCount - 1; row -= 1 }
            return row >= 0 ? (row, col) : nil
        }
    }
}

/// The editable field overlaid on a rendered table cell. It carries its own
/// edit target so the text view needs no per-instance stored state, and acts as
/// its own delegate to commit on Return/Tab and cancel on Escape.
final class MarkdownTableCellField: NSTextField, NSTextFieldDelegate {
    private weak var host: MarkdownTextView?
    private(set) var editContext: TableCellEditContext?
    /// One-shot commit latch; `invalidateForForeignEdit` (colocated
    /// foreign-edit seam) disarms it when stale coordinates must not commit.
    var didCommit = false
    private(set) var hasPendingChanges = false

    // The field paints over both grid strokes, but their shared edge belongs
    // to the grid's hit test. An active cell must not steal its neighbor's
    // first pixel. AppKit passes hit-test points in the superview's coordinates.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let context = editContext else { return super.hitTest(point) }
        let border = MarkdownTableGridLayout.defaultBorder * context.cellScale
        guard frame.insetBy(dx: border, dy: border).contains(point) else { return nil }
        return super.hitTest(point)
    }

    func reportPendingChanges(_ pending: Bool) {
        guard hasPendingChanges != pending else { return }
        hasPendingChanges = pending
        NotificationCenter.default.post(name: .hiMarkdownTableCellDirtyStateChanged, object: self)
    }
    func configure(host: MarkdownTextView, context: TableCellEditContext) {
        self.host = host
        self.editContext = context
        let padded = MarkdownTableCellFieldCell(textCell: context.initialText)
        cell = padded
        stringValue = context.initialText
        delegate = self
        applyGridAppearance(host: host, context: context, cell: padded)
    }

    func updateLayout(_ context: TableCellEditContext, editor: NSTextView, refreshAppearance: Bool) {
        guard let host, let padded = cell as? MarkdownTableCellFieldCell else { return }
        let old = editContext
        editContext = context
        guard refreshAppearance || old?.cellFrame != context.cellFrame || old?.cellScale != context.cellScale else { return }
        frame = context.cellFrame
        applyGridAppearance(host: host, context: context, cell: padded)
        _ = padded.setUpFieldEditorAttributes(editor)
        alignEditorContent(editor)
        if old?.cellFrame.size != context.cellFrame.size || old?.cellScale != context.cellScale {
            revealInsertionLineAfterReflow(in: editor)
        }
    }

    /// Replaces the field editor's default focus selection (which selects the
    /// whole cell text) with a zero-length caret. With `focusPoint` (a click in
    /// `view`'s coordinates) the caret lands at the nearest insertion point to the
    /// click; otherwise it goes to the text end, or the start when `caretAtStart`
    /// (arrow-right / Up / Down into a cell land at its start, continuing the
    /// motion). Must run after `makeFirstResponder`, once the editor exists.
    func placeCaret(forFocusPoint focusPoint: NSPoint?, in view: NSView, clickCount: Int = 1, caretAtStart: Bool = false) {
        guard let editor = currentEditor() as? NSTextView else { return }
        let end = (editor.string as NSString).length
        var caret = caretAtStart ? 0 : end
        if let focusPoint {
            let pointInEditor = editor.convert(focusPoint, from: view)
            caret = min(editor.characterIndexForInsertion(at: pointInEditor), end)
        }
        editor.setSelectedRange(NSRange(location: caret, length: 0))
        if clickCount == 2 { editor.selectWord(nil) }
        if clickCount >= 3 { editor.selectParagraph(nil) }
    }

    /// Format the live field, keeping its draft private until the cell is saved.
    /// An explicit format action accepts visible IME text before editing its range,
    /// just as a document-level structured edit does.
    func applyInlineEdit(_ makeEdit: (String, NSRange) -> MarkdownInlineEdit?) {
        guard let editor = currentEditor() as? NSTextView else { return }
        let draft = acceptEditingText(in: editor)
        guard let edit = makeEdit(draft, editor.selectedRange()),
              editor.shouldChangeText(in: edit.replacementRange, replacementString: edit.replacementString) else { return }
        editor.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        editor.didChangeText()
        editor.setSelectedRange(edit.selectedRangeAfterEdit)
    }

    func commitEdit() {
        guard !didCommit, let editContext, let host else { return }
        didCommit = true
        let version = host.markdownContainer?.textVersion
        let draft = acceptEditingText(in: currentEditor() as? NSTextView)
        guard host.activeTableCellField === self, host.markdownContainer?.textVersion == version,
              !draft.isLiterallyEqual(to: editContext.initialText) else { return }
        host.applyTableCellEdit(carrierLocation: editContext.carrierLocation, sourceRow: editContext.sourceRow,
                                column: editContext.column, newText: draft)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            // Return commits and closes (predictable "done"); Tab moves on.
            host?.finishTableCellKeyboardEditing(commit: true)
            return true
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        case #selector(NSResponder.insertTab(_:)):
            host?.navigateTableCellEditor(.forward)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            host?.navigateTableCellEditor(.backward)
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard !canMoveVerticallyWithinCell(textView, forward: false) else { return false }
            host?.navigateTableCellEditorToRow(rowDelta: -1)
            return true
        case #selector(NSResponder.moveDown(_:)):
            guard !canMoveVerticallyWithinCell(textView, forward: true) else { return false }
            host?.navigateTableCellEditorToRow(rowDelta: 1)
            return true
        case #selector(NSResponder.moveLeft(_:)):
            // At the cell's start, Left moves to the previous cell; otherwise let
            // the field editor move the caret within the cell text.
            guard let editor = currentEditor(), editor.selectedRange == NSRange(location: 0, length: 0) else { return false }
            host?.navigateTableCellEditor(.backward, isArrowKey: true)
            return true
        case #selector(NSResponder.moveRight(_:)):
            // At the cell's end, Right moves to the next cell; otherwise move the
            // caret within the cell text.
            guard textView.selectedRange() == NSRange(location: textView.string.utf16.count, length: 0) else { return false }
            host?.navigateTableCellEditor(.forward, isArrowKey: true, caretAtStart: true)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            host?.finishTableCellKeyboardEditing(commit: false)
            return true
        default:
            return false
        }
    }

    /// Commit when the field editor truly ends editing (click-away, window
    /// resign). Unlike overriding `resignFirstResponder`, this is NOT raised by
    /// the internal `becomeFirstResponder` → field-editor handoff that fires the
    /// instant the field opens, so it no longer dismisses the editor before the
    /// user can type. Guarded so it only acts on the active, not-yet-committed
    /// field.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard host?.activeTableCellField === self, !didCommit else { return }
        host?.dismissTableCellEditor(commit: true)
    }
}

/// An `NSTextFieldCell` that insets its text by `textInset` on every axis, so
/// the in-place cell editor's text sits where the grid drew the cell's content
/// (the grid pads each cell by `cellPadX`/`cellPadY`, scaled to the drawn size).
/// Without the inset the borderless field's text hugs the cell's left edge and
/// the glyphs jump left/up the instant the editor opens.
final class MarkdownTableCellFieldCell: NSTextFieldCell {
    var textInset: NSSize = .zero

    // AppKit's shared field editor otherwise records keystrokes on the window's
    // document undo manager. Those ranges become invalid when the field closes.
    private lazy var cellEditor: NSTextView = {
        let editor = MarkdownTableNativeFieldEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.allowsUndo = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { cellEditor }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        // The grid's TextKit container has no extra fragment padding; AppKit
        // otherwise adds two points inside the already-inset native editor.
        if let view = editor as? NSTextView {
            view.textContainer?.lineFragmentPadding = 0
            if let host = controlView?.superview as? MarkdownTextView {
                view.insertionPointColor = host.insertionPointColor
                view.selectedTextAttributes = host.selectedTextAttributes
            }
        }
        return editor
    }

    private func contentRect(in bounds: NSRect) -> NSRect {
        guard !bounds.isNull, !bounds.isInfinite else { return .zero }
        // AppKit also asks for editing geometry while a field is being sized.
        // Over-insetting those narrow bounds produces CGRect.null (infinite origin).
        let dx = min(textInset.width, max(0, (bounds.width - 1) / 2))
        let dy = min(textInset.height, max(0, (bounds.height - 1) / 2))
        return bounds.insetBy(dx: dx, dy: dy)
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: contentRect(in: rect))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        super.titleRect(forBounds: contentRect(in: rect))
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: contentRect(in: rect), in: controlView, editor: editor, delegate: delegate, event: event)
        if let editor = editor as? NSTextView { (controlView as? MarkdownTableCellField)?.alignEditorContent(editor) }
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: contentRect(in: rect), in: controlView, editor: editor, delegate: delegate, start: start, length: length)
        if let editor = editor as? NSTextView { (controlView as? MarkdownTableCellField)?.alignEditorContent(editor) }
    }
}

private final class MarkdownTableNativeFieldEditor: NSTextView {
    private let typingUndoManager = UndoManager()
    override var undoManager: UndoManager? { typingUndoManager }

    // The window handles undo: by default and uses its document undo manager.
    // A cell draft has a separate history until it commits. Handle both menu
    // actions here, including when that history is empty.
    @objc(undo:) func undoDraft(_ sender: Any?) { typingUndoManager.undo() }
    @objc(redo:) func redoDraft(_ sender: Any?) { typingUndoManager.redo() }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoDraft(_:)): return typingUndoManager.canUndo
        case #selector(redoDraft(_:)): return typingUndoManager.canRedo
        default: return super.validateMenuItem(menuItem)
        }
    }

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard let plain = board.string(forType: .string) ?? MarkdownClipboardCommands.tabularText(from: board) else {
            super.paste(sender)
            return
        }
        insertText(MarkdownTablePaste.sanitizeForSingleCell(plain), replacementRange: selectedRange())
    }
}
