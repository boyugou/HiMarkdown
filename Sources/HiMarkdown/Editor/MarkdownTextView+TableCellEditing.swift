import AppKit
import MarkdownCore

extension MarkdownTextView {
    /// Maps a click on a concealed table's rendered grid to a single cell and
    /// opens an in-place editor over it, so a cell is edited directly in the
    /// rendered view instead of dropping the whole table into raw pipe source.
    /// Returns true when the click landed on a grid cell (and was handled).
    ///
    /// Only fires for a concealed table grid (caret outside the table); a table
    /// the caret is already inside renders as editable source and is left to the
    /// normal text path.
    func handleTableCellClick(at point: NSPoint) -> Bool {
        guard let context = tableCellEditContext(at: point) else { return false }
        beginTableCellEditing(context, focusPoint: point)
        return true
    }

    /// Uses the geometry carried by the drawn grid to resolve the clicked cell.
    func tableCellEditContext(at point: NSPoint) -> TableCellEditContext? {
        let hitRect = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        for entry in blockImageGlyphDrawRects(in: hitRect) where entry.rect.contains(point) {
            guard let resolved = tableGrid(forCarrierAt: entry.carrierRange.location, gridRect: entry.rect) else {
                return nil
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
        guard let entry = blockImageGlyphDrawRect(forCarrierAt: carrierLocation),
              let resolved = tableGrid(forCarrierAt: carrierLocation, gridRect: entry.rect) else { return nil }
        return tableCellContext(entry: entry, resolved: resolved, displayRow: displayRow, displayColumn: displayColumn)
    }

    private func tableCellContext(entry: (carrierRange: NSRange, rect: NSRect),
                                  resolved: (table: MarkdownTableEditor.TableBlock, layout: MarkdownTableGridLayout),
                                  displayRow: Int, displayColumn: Int) -> TableCellEditContext? {
        guard let cellRect = resolved.layout.cellRect(row: displayRow, column: displayColumn) else {
            return nil
        }
        let table = resolved.table
        let sourceRow = MarkdownTableEditor.sourceRowIndex(forDisplayRow: displayRow, isHeaderless: table.isHeaderless)
        guard sourceRow < table.cells.count, displayColumn < resolved.layout.columnCount else { return nil }

        let scale = entry.rect.width / max(1, resolved.layout.totalWidth)
        // Outset the field by one (scaled) grid border on every side so its opaque
        // background covers the cell's own bordering grid lines. A cell rect runs
        // from one grid line's center to the next (it starts at `border/2`), so a
        // field placed exactly on it leaves a half-line-wide sliver of the
        // full-height border exposed beside the opaque field — read as a stray
        // vertical line spanning the table (worst on the left column's outer
        // border). The field's text area is unchanged: `configure` widens the
        // text inset by the same border, so the outset is pure background.
        let border = resolved.layout.border * scale
        let screenRect = NSRect(
            x: entry.rect.minX + cellRect.minX * scale - border,
            y: entry.rect.minY + cellRect.minY * scale - border,
            width: cellRect.width * scale + border * 2,
            height: cellRect.height * scale + border * 2
        )
        let rawText = displayColumn < table.cells[sourceRow].count
            ? MarkdownTableModel.editingText(
                forSourceCell: table.cells[sourceRow][displayColumn].trimmingCharacters(in: .whitespaces),
                syntaxOptions: markdownContainer?.syntaxOptions ?? .default
              )
            : ""
        // The separator row (source index 1) carries the column's alignment as
        // colon markers (`:---:` center, `---:` right, `:---`/`---` left). The
        // grid image already renders cells this way (MarkdownTableImageRenderer's
        // own textAlignment(for:) mapping); without matching it here, the field's
        // NSTextField default (left) visibly snaps a center/right cell's text to
        // the left the instant the editor opens over it.
        let alignment: MarkdownColumnAlignment = {
            guard table.cells.count > 1 else { return .none }
            let separatorLine = "|" + table.cells[1].joined(separator: "|") + "|"
            let alignments = MarkdownParser().parseColumnAlignments(separatorLine)
            return displayColumn < alignments.count ? alignments[displayColumn] : .none
        }()
        return TableCellEditContext(
            carrierLocation: entry.carrierRange.location,
            sourceRow: sourceRow,
            column: displayColumn,
            displayRow: displayRow,
            columnCount: resolved.layout.columnCount,
            displayRowCount: resolved.layout.rowCount,
            cellFrame: screenRect,
            initialText: rawText,
            cellScale: scale,
            isHeader: !table.isHeaderless && displayRow == 0,
            alignment: alignment
        )
    }

    /// The opaque fill for the in-place cell editor, matching the grid cell it
    /// covers: the themed header shade, the zebra tint on alternating data rows,
    /// or the plain canvas. Source row indices include the separator and the
    /// synthetic header of a headerless table, so data rows always start at 2.
    func tableCellFieldBackground(for context: TableCellEditContext) -> NSColor {
        guard let palette = markdownContainer?.renderSettings.palette else { return backgroundColor }
        if context.isHeader { return palette.color(.codeBackground) }
        let base = palette.color(.background)
        if context.sourceRow >= 2, (context.sourceRow - 2) % 2 == 1 {
            return base.blended(withFraction: 0.45, of: palette.color(.codeBackground)) ?? base
        }
        return base
    }

    private func tableGrid(forCarrierAt carrierLocation: Int, gridRect: NSRect) -> (table: MarkdownTableEditor.TableBlock, layout: MarkdownTableGridLayout)? {
        guard gridRect.width > 0, let textStorage, carrierLocation >= 0, carrierLocation < textStorage.length,
              let glyph = textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLocation, effectiveRange: nil) as? MarkdownBlockImageGlyph,
              let layout = glyph.tableLayout,
              let table = MarkdownTableEditor.parseTableBlock(text: string, cursorLocation: carrierLocation, allowHeaderless: true),
              table.blockRange.location == carrierLocation else { return nil }
        return (table, layout)
    }

    /// Opens the in-place editor on a specific display cell, building its context
    /// from current layout. Used to start editing without a click — e.g. right
    /// after Insert Table, which seeds the first cell so the user can type the
    /// header immediately (a frozen grid would otherwise hide the inserted
    /// scaffold text under the rendered image). `selectAll` selects the cell's
    /// existing text on open, so typing replaces a placeholder in one keystroke.
    func openTableCellEditor(carrierLocation: Int, displayRow: Int, displayColumn: Int, selectAll: Bool = false) {
        if let layoutManager, let textContainer {
            layoutManager.ensureLayout(for: textContainer)
        }
        guard let context = makeTableCellContext(
            carrierLocation: carrierLocation,
            displayRow: displayRow,
            displayColumn: displayColumn
        ) else { return }
        beginTableCellEditing(context, selectAll: selectAll)
    }

    /// Opens an in-place editor over `context`'s cell. `focusPoint` (a click, in
    /// this text view's coordinates) places the caret near where the user
    /// clicked; nil (Tab/Shift-Tab navigation) lands the caret at the cell text's
    /// end. `selectAll` selects the existing text (used by Insert Table). The
    /// document's scroll origin is held across the focus handoff so focusing the
    /// overlay field doesn't yank the viewport.
    private func beginTableCellEditing(_ target: TableCellEditContext, focusPoint: NSPoint? = nil, selectAll: Bool = false, caretAtStart: Bool = false) {
        var updatedCarrier: Int?
        if let field = activeTableCellField, let editing = field.editContext {
            let edited = !field.stringValue.isLiterallyEqual(to: editing.initialText)
            let oldLength = textStorage?.length ?? 0
            dismissTableCellEditor(commit: edited)
            if edited {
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
        DispatchQueue.main.async { [weak self, updatedCarrier] in
            guard let self, self.window != nil else { return }
            let context: TableCellEditContext
            if let updatedCarrier {
                guard let updated = self.makeTableCellContext(carrierLocation: updatedCarrier,
                                                              displayRow: target.displayRow, displayColumn: target.column) else { return }
                context = updated
            } else {
                context = target
            }
            let caretPoint = focusPoint.map { point in
                NSPoint(x: point.x + context.cellFrame.minX - target.cellFrame.minX,
                        y: point.y + context.cellFrame.minY - target.cellFrame.minY)
            }
            let scrollView = self.enclosingScrollView
            let preservedOrigin = scrollView?.contentView.bounds.origin
            let field = MarkdownTableCellField(frame: context.cellFrame)
            field.configure(host: self, context: context)
            self.addSubview(field)
            self.window?.makeFirstResponder(field)
            field.placeCaret(forFocusPoint: caretPoint, in: self, caretAtStart: caretAtStart)
            if selectAll { field.currentEditor()?.selectAll(nil) }
            // Becoming first responder can scroll the document to reveal the
            // overlay's host location; pin the viewport so opening a cell editor
            // doesn't move the page.
            if let scrollView, let preservedOrigin, scrollView.contentView.bounds.origin != preservedOrigin {
                scrollView.contentView.scroll(to: preservedOrigin)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            // Surface the structural toolbar for the grid being edited; the
            // caret stays outside the table, so the selection-driven path won't.
            self.updateTableToolbar()
        }
    }

    /// Opens the editor on the adjacent cell in `navigation` (Tab forward,
    /// Shift-Tab backward), or appends/closes at the grid edge. The current cell
    /// is committed only when its text actually changed; an unchanged cell skips
    /// the commit (and its synchronous grid re-render) so pure traversal doesn't
    /// flicker. The next cell's field opens on the next tick so the grid geometry
    /// settles after a committing edit.
    func navigateTableCellEditor(_ navigation: TableCellNavigation, appendsRowPastEnd: Bool = true, caretAtStart: Bool = false) {
        guard let field = activeTableCellField, let context = field.editContext else { return }
        let edited = !field.stringValue.isLiterallyEqual(to: context.initialText)
        let next = context.adjacentCell(navigation)
        // Commit on an actual edit, and always at the edge (appending a row, or
        // closing, needs the cell saved first).
        dismissTableCellEditor(commit: edited || next == nil)
        guard let next else {
            // Tab past the table's last cell appends a new row and edits its
            // first cell, so a grid grows by Tab the way raw source grows via
            // ⌘-Return. (Shift-Tab before the first cell just closes.) Arrow-key
            // traversal does not append — it stops at the grid's edge.
            if navigation == .forward, appendsRowPastEnd { appendTableRowAndEdit(context: context) }
            return
        }
        moveCellEditor(toDisplayRow: next.displayRow, displayColumn: next.displayColumn, carrierLocation: context.carrierLocation, caretAtStart: caretAtStart)
    }

    /// Opens the cell `rowDelta` rows away in the same column (Up = -1, Down = +1),
    /// or no-ops at the grid's top/bottom edge. Like the horizontal navigation, an
    /// unchanged cell skips the commit/re-render so traversal doesn't flicker.
    func navigateTableCellEditorToRow(rowDelta: Int) {
        guard let field = activeTableCellField, let context = field.editContext else { return }
        let targetRow = context.displayRow + rowDelta
        guard targetRow >= 0, targetRow < context.displayRowCount else { return }
        dismissTableCellEditor(commit: !field.stringValue.isLiterallyEqual(to: context.initialText))
        moveCellEditor(toDisplayRow: targetRow, displayColumn: context.column, carrierLocation: context.carrierLocation, caretAtStart: true)
    }

    /// Opens the cell editor on a target display cell after the active one was
    /// dismissed, deferred so a committing edit's grid re-render settles first.
    private func moveCellEditor(toDisplayRow displayRow: Int, displayColumn: Int, carrierLocation: Int, caretAtStart: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let nextContext = self.makeTableCellContext(
                      carrierLocation: carrierLocation,
                      displayRow: displayRow,
                      displayColumn: displayColumn
                  ) else { return }
            self.beginTableCellEditing(nextContext, caretAtStart: caretAtStart)
        }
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
        let newDisplayRow = context.displayRowCount
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let newContext = self.makeTableCellContext(
                      carrierLocation: context.carrierLocation,
                      displayRow: newDisplayRow,
                      displayColumn: 0
                  ) else { return }
            self.beginTableCellEditing(newContext)
        }
    }

    /// The active in-place cell editor, if any (a subview, so no stored state on
    /// the text view is needed).
    var activeTableCellField: MarkdownTableCellField? {
        subviews.compactMap { $0 as? MarkdownTableCellField }.first
    }

    func dismissTableCellEditor(commit: Bool) {
        guard let field = activeTableCellField else { return }
        if commit { field.commitEdit() }
        field.removeFromSuperview()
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
    let cellFrame: NSRect
    let initialText: String
    /// The grid image's on-screen scale (drawn width / native width). The field
    /// matches the grid's visual text size by scaling the body font by this, so
    /// the cell text doesn't jump in size when the editor opens over it.
    let cellScale: CGFloat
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
    func configure(host: MarkdownTextView, context: TableCellEditContext) {
        self.host = host
        self.editContext = context
        // A cell that insets text by the grid's scaled padding and is borderless,
        // so the editable text lines up with where the grid drew it instead of
        // jumping by the bezel inset on open. The cell is identity-replaced so
        // its inset/scroll config survives.
        let scale = max(0.1, context.cellScale)
        // The frame is outset by one scaled border on each side (see
        // `makeTableCellContext`) so the opaque background covers the cell's grid
        // lines; add that border to the text inset so the editable text still
        // sits exactly where the grid drew the cell content.
        let border = MarkdownTableGridLayout.defaultBorder * scale
        let padded = MarkdownTableCellFieldCell(textCell: context.initialText)
        padded.textInset = NSSize(
            width: MarkdownTableGridLayout.defaultCellPadX * scale + border,
            height: MarkdownTableGridLayout.defaultCellPadY * scale + border
        )
        padded.isScrollable = true
        padded.wraps = false
        padded.isEditable = true
        padded.isSelectable = true
        padded.alignment = Self.textAlignment(for: context.alignment)
        cell = padded
        stringValue = context.initialText
        delegate = self
        isBordered = false
        isBezeled = false
        // Keep a focus ring as the "this cell is being edited" affordance — it
        // outlines the cell rect without insetting the text (so no jump).
        focusRingType = .default
        drawsBackground = true
        // Opaque background matching the grid cell's own fill (themed header
        // shade, zebra-striped data row, or plain canvas) so the editor blends
        // into the grid instead of painting a system-colored block over a themed
        // table; the rendered cell underneath can't bleed through as doubled text.
        backgroundColor = host.tableCellFieldBackground(for: context)
        // Match the grid's text size and weight (body font scaled by the image's
        // on-screen scale; headers are semibold), so the glyphs are the same size
        // and shape as the rendered cell — no size jump on open.
        let bodyFontSize = CGFloat(host.markdownContainer?.renderSettings.bodyFontSize ?? 15)
        font = host.markdownContainer?.renderer.bodyFont(
            ofSize: bodyFontSize * scale,
            weight: context.isHeader ? .semibold : .regular
        ) ?? NSFont.systemFont(ofSize: bodyFontSize * scale)
        textColor = host.markdownContainer?.renderSettings.palette.color(.text)
        // A cell whose grid content wraps to multiple lines (its row is clearly
        // taller than one text line) is edited as wrapping multi-line text — with
        // the grid's word wrapping — so long content isn't truncated
        // to a single line. A single-line cell stays single-line, vertically
        // centered exactly as the grid drew it (no jump on open).
        let resolvedFont = font ?? NSFont.systemFont(ofSize: bodyFontSize * scale)
        let lineHeight = NSLayoutManager().defaultLineHeight(for: resolvedFont)
        let contentHeight = context.cellFrame.height - 2 * (MarkdownTableGridLayout.defaultCellPadY * scale + border)
        let wraps = contentHeight > lineHeight * 1.5
        padded.wraps = wraps
        padded.isScrollable = !wraps
        // Explicit lines may be pasted or inserted even into a previously short cell.
        usesSingleLineMode = false
        lineBreakMode = wraps ? MarkdownTableGridLayout.cellLineBreakMode : .byTruncatingTail
        setAccessibilityLabel(L("Edit table cell"))
    }

    /// Mirrors `MarkdownTableImageRenderer`'s own mapping so the field's text
    /// alignment matches how the grid image it overlays was drawn.
    private static func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .right: return .right
        case .center: return .center
        case .left, .none: return .left
        }
    }

    /// Replaces the field editor's default focus selection (which selects the
    /// whole cell text) with a zero-length caret. With `focusPoint` (a click in
    /// `view`'s coordinates) the caret lands at the nearest insertion point to the
    /// click; otherwise it goes to the text end, or the start when `caretAtStart`
    /// (arrow-right / Up / Down into a cell land at its start, continuing the
    /// motion). Must run after `makeFirstResponder`, once the editor exists.
    func placeCaret(forFocusPoint focusPoint: NSPoint?, in view: NSView, caretAtStart: Bool = false) {
        guard let editor = currentEditor() as? NSTextView else { return }
        let end = (stringValue as NSString).length
        var caret = caretAtStart ? 0 : end
        if let focusPoint {
            let pointInEditor = editor.convert(focusPoint, from: view)
            caret = min(editor.characterIndexForInsertion(at: pointInEditor), end)
        }
        editor.setSelectedRange(NSRange(location: caret, length: 0))
    }

    /// Wraps the field editor's current selection in the inline style's
    /// delimiters (`**`, `*`, `` ` ``, …), so ⌘B/⌘I/etc. format a cell while it
    /// is being edited. The container's inline-format commands no-op while a cell
    /// field owns first responder (their `isActiveEditor` guard requires the text
    /// view), so the field handles them itself, reusing the same edit core the
    /// document uses. Returns false when there is no field editor or the edit
    /// does not apply, so the caller can fall back to the document path.
    func wrapSelectionInStyle(_ style: MarkdownInlineStyle) -> Bool {
        guard let editor = currentEditor() as? NSTextView,
              let edit = MarkdownInlineEditor.edit(
                text: stringValue,
                selectedRange: editor.selectedRange(),
                style: style
              ),
              editor.shouldChangeText(in: edit.replacementRange, replacementString: edit.replacementString) else {
            return false
        }
        editor.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        editor.didChangeText()
        editor.setSelectedRange(edit.selectedRangeAfterEdit)
        return true
    }

    func commitEdit() {
        guard !didCommit, let editContext, let host else { return }
        didCommit = true
        host.applyTableCellEdit(
            carrierLocation: editContext.carrierLocation,
            sourceRow: editContext.sourceRow,
            column: editContext.column,
            newText: stringValue
        )
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            // Return commits and closes (predictable "done"); Tab moves on.
            host?.dismissTableCellEditor(commit: true)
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
            host?.navigateTableCellEditor(.backward)
            return true
        case #selector(NSResponder.moveRight(_:)):
            // At the cell's end, Right moves to the next cell; otherwise move the
            // caret within the cell text.
            let end = (stringValue as NSString).length
            guard let editor = currentEditor(), editor.selectedRange == NSRange(location: end, length: 0) else { return false }
            host?.navigateTableCellEditor(.forward, appendsRowPastEnd: false, caretAtStart: true)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            didCommit = true // suppress commit on cancel
            host?.dismissTableCellEditor(commit: false)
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
        (editor as? NSTextView)?.textContainer?.lineFragmentPadding = 0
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

    override func paste(_ sender: Any?) {
        let board = NSPasteboard.general
        guard let plain = board.string(forType: .string) ?? MarkdownClipboardCommands.tabularText(from: board) else {
            super.paste(sender)
            return
        }
        insertText(MarkdownTablePaste.sanitizeForSingleCell(plain), replacementRange: selectedRange())
    }
}
