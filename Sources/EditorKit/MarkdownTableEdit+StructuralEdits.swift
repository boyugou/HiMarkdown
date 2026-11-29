import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// Maps a rendered-grid display row to its index in `TableBlock.cells`.
    ///
    /// A headed grid draws the header (display 0) then the data rows, dropping the
    /// separator at `cells` index 1 — so display row 0 is `cells[0]` and every
    /// later display row `d` is `cells[d + 1]`. A headerless grid draws no header
    /// band: display row 0 is the first *data* row (`cells[2]`), so every display
    /// row `d` is `cells[d + 2]`.
    static func sourceRowIndex(forDisplayRow displayRow: Int, isHeaderless: Bool = false) -> Int {
        if isHeaderless { return displayRow + 2 }
        return displayRow == 0 ? 0 : displayRow + 1
    }

    /// Replaces the text of one header/data cell of the table the cursor is in,
    /// keeping the source spelling and padding of surrounding cells.
    /// A raw `|` in `newText` is escaped to `\|` and line breaks use inline
    /// `<br>` tags so each source row stays on one physical line. The separator row
    /// (index 1) is not an editable content cell. Returns nil for an out-of-range
    /// cell or an unchanged value.
    ///
    /// This is the source-edit core of WYSIWYG table editing (O12): the rendered
    /// grid maps a click to (row, column), an in-place field collects the text,
    /// and committing applies this edit back to the pipe source.
    static func setCellTextEdit(
        text: String,
        selectedRange: NSRange,
        row: Int,
        column: Int,
        newText: String,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              row >= 0, row < table.cells.count, row != 1,
              column >= 0 else {
            return nil
        }
        let columnCount = table.cells.map(\.count).max() ?? 0
        guard column < columnCount else { return nil }

        guard let rowRange = sourceRowRange(row, in: table, source: source) else { return nil }
        let raw = source.substring(with: rowRange)
        let parsed = MarkdownTableRow(raw)
        let stored = table.cells[row].indices.contains(column) ? table.cells[row][column] : ""
        let input = newText.trimmingCharacters(in: .whitespaces)
        guard !input.isLiterallyEqual(to: MarkdownTableModel.editingText(forSourceCell: stored, syntaxOptions: syntaxOptions)) else { return nil }
        let value = MarkdownTableModel.sourceCell(forEditingText: input)
        var replacementRange = rowRange
        var replacement: String
        if let range = parsed.contentRange(column: column) {
            var insertion = value
            // A trailing backslash must not escape a compact row's next delimiter.
            if insertion.utf8.last == UInt8(ascii: "\\"), NSMaxRange(range) < parsed.contentEnd,
               (raw as NSString).character(at: NSMaxRange(range)) == 0x7C {
                insertion += " "
            }
            replacement = (raw as NSString).replacingCharacters(in: range, with: insertion)
            if column == 0, parsed.cellRanges[0].location == 0,
               value.isEmpty || !MarkdownTableLineClassifier.isTableContinuationLine(replacement) {
                // Preserve the indent while protecting an empty first cell or a
                // value that could otherwise be interpreted as a heading/list.
                let indent = raw.prefix { $0 == " " || $0 == "\t" }
                replacement.insert("|", at: replacement.utf16.index(replacement.utf16.startIndex, offsetBy: indent.utf16.count))
            }
            if value.isEmpty, column == parsed.cellRanges.count - 1,
               NSMaxRange(parsed.cellRanges[column]) == parsed.contentEnd { replacement += "|" }
        } else {
            replacement = extendRow(raw, ranges: parsed, through: column, value: value, filler: "")
        }
        let selection = rowRange.location + (MarkdownTableRow(replacement).contentRange(column: column)?.location ?? 0)
        if row == 0, column >= table.cells[1].count,
           let separator = sourceRowRange(1, in: table, source: source) {
            // A ragged data row can expose a virtual header column. Growing that
            // header requires a matching delimiter cell to keep the table valid.
            let lineBreak = NSRange(location: NSMaxRange(rowRange), length: separator.location - NSMaxRange(rowRange))
            let rawSeparator = source.substring(with: separator)
            replacement += source.substring(with: lineBreak)
            replacement += extendRow(rawSeparator, ranges: MarkdownTableRow(rawSeparator), through: column, value: "---", filler: "---")
            replacementRange = NSUnionRange(rowRange, separator)
        }
        return MarkdownBlockEdit(replacementRange: replacementRange, replacementString: replacement,
                                 selectedRangeAfterEdit: NSRange(location: selection, length: 0))
    }

    private static func extendRow(_ raw: String, ranges: MarkdownTableRow, through column: Int, value: String, filler: String) -> String {
        let cells = Array(repeating: filler, count: column - ranges.cellRanges.count) + [value]
        let contents = cells.joined(separator: " | ")
        if ranges.cellRanges.isEmpty {
            // A bare pipe is a valid empty data row inside an existing table.
            return raw + " " + contents + " |"
        }
        if let last = ranges.cellRanges.last, NSMaxRange(last) < ranges.contentEnd {
            return (raw as NSString).replacingCharacters(in: NSRange(location: NSMaxRange(last) + 1, length: 0),
                                                         with: " " + contents + " |")
        }
        return raw + " | " + contents
    }

    /// Resolves a stored source-form table cell to the display text shown in the
    /// rendered grid and the in-place cell editor: the inverse of the `\`/`|`
    /// escaping `setCellTextEdit` applies. A backslash before `|` or `\` is
    /// dropped and the character kept literally; any other backslash sequence
    /// (hand-authored source the table layer never emits) is preserved verbatim
    /// so it round-trips unchanged.
    static func displayText(forSourceCell cell: String) -> String {
        MarkdownTableModel.displayText(forSourceCell: cell)
    }

    /// Inserts a new empty row (matching the current row's column count) above
    /// or below the data row the cursor sits on.
    static func insertRowEdit(text: String, selectedRange: NSRange, below: Bool) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true) else {
            return nil
        }

        let insertIndex: Int
        switch table.rowIndex {
        case 0:
            // "Below" the header means the first data row (after the
            // separator); "above" stays a no-op — nothing precedes a header.
            // This is also how Tab grows a header+separator-only table.
            guard below else { return nil }
            insertIndex = 2
        case 1:
            guard below else { return nil }
            insertIndex = 2
        default:
            insertIndex = below ? table.rowIndex + 1 : table.rowIndex
        }

        var rows = table.cells
        rows.insert(Array(repeating: "", count: table.cells[0].count), at: insertIndex)
        return rebuildEdit(table: table, rows: rows, cursorRow: insertIndex, cursorColumn: 0)
    }

    /// Inserts a new empty column to the left or right of the cursor's column.
    static func insertColumnEdit(text: String, selectedRange: NSRange, after: Bool) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true) else {
            return nil
        }

        let insertColumn = after ? table.columnIndex + 1 : table.columnIndex
        var rows = table.cells
        for index in rows.indices {
            rows[index].insert(index == 1 ? "---" : "", at: min(insertColumn, rows[index].count))
        }
        return rebuildEdit(table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: insertColumn)
    }

    /// Deletes the data row the cursor is on.
    static func deleteRowEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              table.rowIndex >= 2 else {
            return nil
        }
        // A headed table can shed its last data row down to a header+separator
        // (the header keeps the table's identity). A headerless table has no
        // header, so its minimum form is separator + one data row; refuse to
        // delete the only remaining data row rather than degrade it into a bare
        // separator line that no longer parses as a table.
        if table.isHeaderless, table.cells.count <= 3 { return nil }

        var rows = table.cells
        rows.remove(at: table.rowIndex)
        // Land the caret on the next data row (or the prior one when the last was
        // deleted), never on the separator at index 1 — that row isn't editable.
        // With no data rows left, land on the header.
        let cursorRow = rows.count <= 2 ? 0 : min(table.rowIndex, rows.count - 1)
        return rebuildEdit(table: table, rows: rows, cursorRow: cursorRow, cursorColumn: 0)
    }

    /// Deletes the column the cursor is in from every row of the table.
    static func deleteColumnEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true) else {
            return nil
        }
        // Gate on the widest row (the rendered column count), not the header's,
        // so a column visible only in a wider body row can still be deleted.
        let columnCount = table.cells.map(\.count).max() ?? 0
        guard columnCount > 1 else { return nil }

        var rows = table.cells
        let target = table.columnIndex
        for index in rows.indices where target < rows[index].count {
            rows[index].remove(at: target)
        }
        let newWidest = rows.map(\.count).max() ?? 1
        return rebuildEdit(table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: min(target, max(0, newWidest - 1)))
    }

    /// Sets the alignment of the column the cursor is in by rewriting that
    /// column's table separator cell.
    static func setColumnAlignmentEdit(
        text: String,
        selectedRange: NSRange,
        alignment: MarkdownColumnAlignment
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              table.cells.count >= 2 else {
            return nil
        }

        let column = table.columnIndex
        // Widest-row count (not the separator's), so a body-only column aligns.
        let columnCount = table.cells.map(\.count).max() ?? 0
        guard column < columnCount else { return nil }
        var rows = table.cells
        // Grow header AND separator to include the column: a GFM table needs them
        // the same width, so padding only the separator de-tables the header.
        let needed = column + 1
        while rows[0].count < needed { rows[0].append("") }
        while rows[1].count < needed { rows[1].append("---") }
        rows[1][column] = separatorMarker(for: alignment)
        return rebuildEdit(table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: column)
    }

    private static func separatorMarker(for alignment: MarkdownColumnAlignment) -> String {
        switch alignment {
        case .none: return "---"
        case .left: return ":---"
        case .center: return ":---:"
        case .right: return "---:"
        }
    }
}
