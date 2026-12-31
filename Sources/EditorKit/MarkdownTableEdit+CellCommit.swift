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
    /// keeping the source spelling and padding of surrounding cells. Only a table
    /// whose columns line up in the source is padded again, so that they still do.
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
        syntaxOptions: MarkdownSyntaxOptions = .default,
        materializesEmptyCell: Bool = false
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

        let stored = table.cells[row].indices.contains(column) ? table.cells[row][column] : ""
        let changed = changedValue(of: stored, to: newText, syntaxOptions: syntaxOptions)
        guard let value = changed ?? (materializesEmptyCell && !table.cells[row].indices.contains(column) ? "" : nil)
        else { return nil }
        return alignedCellEdit(text: text, table: table, row: row, column: column, value: value)
            ?? unalignedCellEdit(in: source, table: table, row: row, column: column, value: value)
    }

    internal static func unalignedCellEdit(
        in source: NSString, table: TableBlock, row: Int, column: Int, value: String
    ) -> MarkdownBlockEdit? {
        guard let rowRange = sourceRowRange(row, in: table, source: source) else { return nil }
        let raw = source.substring(with: rowRange)
        let rawRow = raw as NSString
        let parsed = MarkdownTableRow(raw)
        let existingRange = parsed.contentRange(column: column)
        var replacementRange = rowRange
        var replacement: String
        var contentEdit: (range: NSRange, value: String)?
        if let range = existingRange {
            var insertion = value
            // A trailing backslash must not escape a compact row's next delimiter.
            if insertion.utf8.last == UInt8(ascii: "\\"), NSMaxRange(range) < parsed.contentEnd,
               rawRow.character(at: NSMaxRange(range)) == 0x7C {
                insertion += " "
            }
            replacement = rawRow.replacingCharacters(in: range, with: insertion)
            let needsLeadingPipe = column == 0 && parsed.cellRanges[0].location == 0
                && (value.isEmpty || !MarkdownTableLineClassifier.isTableContinuationLine(replacement))
            let needsTrailingPipe = value.isEmpty && column == parsed.cellRanges.count - 1
                && NSMaxRange(parsed.cellRanges[column]) == parsed.contentEnd
            if needsLeadingPipe {
                // Preserve the indent while protecting an empty first cell or a
                // value that could otherwise be interpreted as a heading/list.
                let indent = raw.prefix { $0 == " " || $0 == "\t" }
                replacement.insert(
                    "|",
                    at: replacement.utf16.index(replacement.utf16.startIndex, offsetBy: indent.utf16.count)
                )
            }
            if needsTrailingPipe { replacement += "|" }
            let newRange = NSRange(location: range.location, length: insertion.utf16.count)
            // A compact cell can start with a combining mark joined to the
            // delimiter. Both sides of a native edit must use caret boundaries.
            if !needsLeadingPipe, !needsTrailingPipe,
               rawRow.rangeOfComposedCharacterSequences(for: range) == range,
               (replacement as NSString).rangeOfComposedCharacterSequences(for: newRange) == newRange {
                contentEdit = (NSRange(location: rowRange.location + range.location, length: range.length), insertion)
            }
        } else {
            replacement = extendRow(raw, ranges: parsed, through: column, value: value, filler: "")
        }
        let offset = MarkdownTableRow(replacement).contentRange(column: column)?.location ?? 0
        let updatedRow = replacement as NSString
        let cluster = offset < updatedRow.length
            ? updatedRow.rangeOfComposedCharacterSequence(at: offset)
            : NSRange(location: offset, length: 0)
        let selection = rowRange.location + (cluster.location < offset ? NSMaxRange(cluster) : offset)
        if row == 0, column >= table.cells[1].count,
           let separator = sourceRowRange(1, in: table, source: source) {
            // A ragged data row can expose a virtual header column. Growing that
            // header requires a matching delimiter cell to keep the table valid.
            let lineBreak = NSRange(location: NSMaxRange(rowRange), length: separator.location - NSMaxRange(rowRange))
            let rawSeparator = source.substring(with: separator)
            replacement += source.substring(with: lineBreak)
            replacement += extendRow(
                rawSeparator,
                ranges: MarkdownTableRow(rawSeparator),
                through: column,
                value: "---",
                filler: "---"
            )
            replacementRange = NSUnionRange(rowRange, separator)
        } else if let contentEdit {
            replacementRange = contentEdit.range
            replacement = contentEdit.value
        }
        return MarkdownBlockEdit(
            replacementRange: replacementRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selection, length: 0)
        )
    }

    /// The source for the edited text of a cell, or nil when the text is as it was.
    internal static func changedValue(
        of stored: String, to text: String, syntaxOptions: MarkdownSyntaxOptions
    ) -> String? {
        let input = text.trimmingCharacters(in: .whitespaces)
        let shown = MarkdownTableModel.editingText(forSourceCell: stored, syntaxOptions: syntaxOptions)
        guard !input.isLiterallyEqual(to: shown) else { return nil }
        return MarkdownTableModel.sourceCell(
            forEditingText: input, preservingBreaksIn: stored, syntaxOptions: syntaxOptions
        )
    }

    /// Nil for a table that is not padded, where nothing but the cell changes.
    /// With `insertsRowBelow`, an empty row follows and takes the caret.
    internal static func alignedCellEdit(
        text: String, table: TableBlock, row: Int, column: Int, value: String, insertsRowBelow: Bool = false
    ) -> MarkdownBlockEdit? {
        guard table.cells[row].indices.contains(column), isAligned(table, in: text) else { return nil }
        var rows = table.cells
        rows[row][column] = value
        var origins = rows.indices.map(Optional.some)
        let newRow = max(row, 1) + 1
        if insertsRowBelow {
            rows.insert(Array(repeating: "", count: rows[row].count), at: newRow)
            origins.insert(nil, at: newRow)
        }
        let edit = rebuildEdit(
            text: text, table: table, rows: rows,
            cursorRow: insertsRowBelow ? newRow : row, cursorColumn: insertsRowBelow ? 0 : column, rowOrigins: origins
        )
        return insertsRowBelow ? edit : limited(edit, toRow: row, of: table, in: text as NSString)
    }

    /// While every column keeps its width, the other rows stay as they are and are no part of the edit.
    private static func limited(
        _ edit: MarkdownBlockEdit, toRow row: Int, of table: TableBlock, in source: NSString
    ) -> MarkdownBlockEdit {
        guard let range = sourceRowRange(row, in: table, source: source) else { return edit }
        let old = source.substring(with: edit.replacementRange) as NSString
        let new = edit.replacementString as NSString
        let above = range.location - edit.replacementRange.location
        let below = old.length - above - range.length
        guard new.length >= above + below,
              new.substring(to: above).isLiterallyEqual(to: old.substring(to: above)),
              new.substring(from: new.length - below).isLiterallyEqual(to: old.substring(from: old.length - below))
        else { return edit }
        return MarkdownBlockEdit(
            replacementRange: range,
            replacementString: new.substring(with: NSRange(location: above, length: new.length - above - below)),
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit
        )
    }

    private static func extendRow(
        _ raw: String,
        ranges: MarkdownTableRow,
        through column: Int,
        value: String,
        filler: String
    ) -> String {
        let cells = Array(repeating: filler, count: column - ranges.cellRanges.count) + [value]
        let contents = cells.joined(separator: " | ")
        if ranges.cellRanges.isEmpty {
            // A bare pipe is a valid empty data row inside an existing table.
            return raw + " " + contents + " |"
        }
        if let last = ranges.cellRanges.last, NSMaxRange(last) < ranges.contentEnd {
            return (raw as NSString).replacingCharacters(
                in: NSRange(location: NSMaxRange(last) + 1, length: 0),
                with: " " + contents + " |"
            )
        }
        // An empty final cell needs a closing pipe. A trailing separator
        // followed only by whitespace would still look like a missing cell.
        return raw + " | " + contents + (value.isEmpty ? " |" : "")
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
}
