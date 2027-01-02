import Foundation
import MarkdownCore
import MarkdownRender

/// Editing operations specific to Markdown pipe table rows.
public enum MarkdownTableEditor {
    /// Returns the new cursor position when Tab or Shift+Tab is pressed inside a table row,
    /// or `nil` if the cursor is not on a table row.
    ///
    /// Tab moves forward to the next cell's content start; Shift+Tab moves backward.
    /// If Tab is pressed in the last cell of the last table row, a new data row is appended
    /// instead, and the returned range reflects the first cell of the new row.
    public static func tabNavigation(
        text: String,
        selectedRange: NSRange,
        isBackward: Bool
    ) -> TabNavigationResult? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = source.substring(with: lineRange)

        guard MarkdownTableLineClassifier.isTableContinuationLine(line) else { return nil }
        let row = MarkdownTableRow(line)
        guard !row.cellRanges.isEmpty else { return nil }
        // A lone pipe in prose is common. Only the boundaries of a recognized
        // table should change Tab behavior for those lines and empty rows.
        let needsTable = row.delimiterCount < 2 || !isTableRow(line)
        let table = needsTable
            ? parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true)
            : nil
        if needsTable && table == nil { return nil }

        let column = row.column(at: selectedRange.location - lineRange.location)
        if let cell = row.contentRange(column: column + (isBackward ? -1 : 1)) {
            return .moveCursor(to: NSRange(location: lineRange.location + cell.location, length: 0))
        }
        let block = table ?? parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true)
        if let block {
            var next = block.rowIndex + (isBackward ? -1 : 1)
            if next == 1 { next += isBackward ? -1 : 1 }
            if let range = sourceRowRange(next, in: block, source: source) {
                let target = MarkdownTableRow(source.substring(with: range))
                if let cell = target.contentRange(column: isBackward ? target.cellRanges.count - 1 : 0) {
                    return .moveCursor(to: NSRange(location: range.location + cell.location, length: 0))
                }
            }
        }
        guard !isBackward else { return nil }

        // Insert before the existing terminator. This also covers a header-only
        // table: the final source row is its delimiter, which must follow the header.
        let insertion = block.map { NSMaxRange($0.blockRange) } ?? lineRange.location + row.contentEnd
        let indent = block?.leadingIndent ?? String(line.prefix { $0 == " " || $0 == "\t" })
        let count = block?.cells.map(\.count).max() ?? row.cellRanges.count
        return .insertEdit(keyboardRow(in: source, at: insertion, indent: indent, columnCount: count))
    }

    /// Appends a row at the end of an existing grid, including one whose last
    /// displayed cell is empty because the source row is shorter.
    public static func appendRowEdit(text: String, containing location: Int) -> MarkdownBlockEdit? {
        guard let block = parseTableBlock(text: text, cursorLocation: location, allowHeaderless: true),
              let count = block.cells.map(\.count).max(), count > 0 else { return nil }
        return keyboardRow(
            in: text as NSString,
            at: NSMaxRange(block.blockRange),
            indent: block.leadingIndent,
            columnCount: count
        )
    }

    /// Unlike Tab, the row shortcut always inserts immediately below the current
    /// line. Below a header means after its delimiter, including in an empty grid.
    public static func insertRowBelowCaretEdit(text: String, caret: Int) -> MarkdownBlockEdit? {
        guard let block = parseTableBlock(text: text, cursorLocation: caret, allowHeaderless: true) else { return nil }
        if isAligned(block, in: text) {
            return insertRowEdit(in: block, text: text, below: true)
        }
        return keyboardRow(below: block.rowIndex, in: block, source: text as NSString)
    }

    /// Plan both changes against one snapshot. A wider draft must not shift the
    /// insertion, and an invalid cell edit must not consume the draft.
    public static func insertRowBelowCellEdit(
        text: String, selectedRange: NSRange, row: Int, column: Int, draft: String,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let block = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              block.cells.indices.contains(row), row != 1, !(row == 0 && block.isHeaderless),
              let count = block.cells.map(\.count).max(), (0..<count).contains(column) else { return nil }
        let stored = block.cells[row].indices.contains(column) ? block.cells[row][column] : ""
        let value = changedValue(of: stored, to: draft, syntaxOptions: syntaxOptions)
        if let edit = alignedCellEdit(
            text: text, table: block, row: row, column: column, value: value ?? stored, insertsRowBelow: true
        ) { return edit }
        guard let insertion = keyboardRow(below: row, in: block, source: source) else { return nil }
        guard let value else { return insertion }
        guard let cell = unalignedCellEdit(
            in: source, table: block, row: row, column: column, value: value
        ) else { return nil }
        return finishTableEdit(in: source, cell: cell, inserting: insertion)
    }

    private static func keyboardRow(below row: Int, in table: TableBlock, source: NSString) -> MarkdownBlockEdit? {
        guard let count = table.cells.map(\.count).max(), count > 0,
              let range = sourceRowRange(max(row, 1), in: table, source: source) else { return nil }
        return keyboardRow(in: source, at: NSMaxRange(range), indent: table.leadingIndent, columnCount: count)
    }

    private static func keyboardRow(
        in source: NSString,
        at insertion: Int,
        indent: String,
        columnCount: Int
    ) -> MarkdownBlockEdit {
        let lastRange = source.lineRange(for: NSRange(location: max(0, insertion - 1), length: 0))
        let newline = MarkdownLineEndingInference.inferredNewline(
            in: source,
            lineRange: lastRange,
            insertionLocation: insertion
        )
        let newRow = indent + "|" + Array(repeating: "    |", count: columnCount).joined()
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: insertion, length: 0),
            replacementString: newline + newRow,
            selectedRangeAfterEdit: NSRange(location: insertion + (newline + indent + "| ").utf16.count, length: 0)
        )
    }

    /// Reports whether `location` lies on a row of a valid Markdown pipe table (a contiguous
    /// run of pipe-bearing lines whose second line is a separator). Clamps out-of-range
    /// locations safely and returns `false` for plain paragraphs or lone pipe lines
    /// that lack a separator row. Pass `allowHeaderless: true` to also recognize a
    /// headerless table (first line is the separator, no header line above it).
    public static func isInsideTable(text: String, location: Int, allowHeaderless: Bool = false) -> Bool {
        parseTableBlock(text: text, cursorLocation: location, allowHeaderless: allowHeaderless) != nil
    }

    public static func isValidSelectionRange(_ range: NSRange, in source: NSString) -> Bool {
        MarkdownSelectionRangeValidator.isValid(range, in: source)
    }

    // MARK: - Private helpers

    public static func isTableRow(_ line: String) -> Bool {
        MarkdownTableModel.isTableRow(line)
    }
}

public enum TabNavigationResult {
    case moveCursor(to: NSRange)
    case insertEdit(MarkdownBlockEdit)
}
