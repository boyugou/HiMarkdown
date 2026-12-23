import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// The parsed-table model is shared with the renderer; see `MarkdownTableModel`.
    typealias TableBlock = MarkdownTableModel.TableBlock

    /// Identifies the contiguous run of table lines surrounding `cursorLocation`
    /// and splits each into cells. A valid block has at least two lines whose
    /// second line is a table separator.
    ///
    /// When `allowHeaderless` is true, a run whose *first* line is the separator
    /// (a headerless table) is also accepted: an empty header row is synthesized
    /// into `cells` at index 0 so `cells[0]`/`cells[1]` stay header/separator for
    /// every consumer, and `table.isHeaderless` is set. `rowIndex`/`columnIndex`
    /// are always `cells`-relative (the synthetic header is accounted for), so
    /// editing commands can pass `allowHeaderless: true` and read `cells[rowIndex]`
    /// directly. The synthetic header must never be written back to source — that
    /// would grow a real header line and de-headerless the table — so
    /// `rebuildEdit` drops `cells[0]` whenever `table.isHeaderless`. Delegates to
    /// the shared `MarkdownTableModel` so the renderer and editor parse identically.
    static func parseTableBlock(text: String, cursorLocation: Int, allowHeaderless: Bool = false) -> TableBlock? {
        MarkdownTableModel.parseTableBlock(text: text, cursorLocation: cursorLocation, allowHeaderless: allowHeaderless)
    }

    /// Coordinates in the parsed grid, including cells padded for display.
    struct StructuralCell {
        public let row: Int
        public let column: Int

        public init(row: Int, column: Int) {
            self.row = row
            self.column = column
        }
    }

    /// Whether the first column of the table at the selection is drawn at the right edge.
    static func startsAtRight(text: String, selectedRange: NSRange, cell: StructuralCell? = nil) -> Bool {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell) else { return false }
        return MarkdownWritingDirection.ofTable(table.cells) == .rightToLeft
    }

    internal static func structuralTable(
        text: String,
        selectedRange: NSRange,
        cell: StructuralCell?
    ) -> TableBlock? {
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: text as NSString),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true)
        else {
            return nil
        }
        guard let cell else { return table }
        guard table.cells.indices.contains(cell.row), cell.column >= 0,
              table.cells.contains(where: { $0.indices.contains(cell.column) }) else { return nil }
        return TableBlock(
            blockRange: table.blockRange, cells: table.cells, rowIndex: cell.row, columnIndex: cell.column,
            newline: table.newline, leadingIndent: table.leadingIndent, isHeaderless: table.isHeaderless
        )
    }

    /// Rebuilds the table block from `rows` and returns an edit replacing the
    /// original block range. The cursor lands in the first content position of
    /// `cursorColumn` on `cursorRow`.
    ///
    /// `rows` and `cursorRow` are `cells`-relative (as produced by the structural
    /// edits over `table.cells`). For a headerless table `cells[0]` is a synthetic
    /// empty header that is not present in the source; it is dropped here (and
    /// `cursorRow` rebased down by one) before the join, so the rebuilt block
    /// stays headerless and no blank header line leaks into the file.
    ///
    /// A table whose columns line up in the source keeps lining up.
    static func rebuildEdit(
        text: String,
        table: TableBlock,
        rows: [[String]],
        cursorRow: Int,
        cursorColumn: Int,
        rowOrigins: [Int?]? = nil
    ) -> MarkdownBlockEdit {
        var rows = rows
        var cursorRow = cursorRow
        let firstPhysicalRow = table.isHeaderless ? 1 : 0
        let origins = (rowOrigins ?? rows.indices.map(Optional.some)).dropFirst(firstPhysicalRow)
            .map { $0.map { $0 - firstPhysicalRow } }
        if table.isHeaderless {
            if !rows.isEmpty { rows.removeFirst() }
            cursorRow -= 1
        }
        // Re-apply the block's leading indent (a table nested in a list item)
        // to every rebuilt row, so a structural edit doesn't flatten the table
        // out to column 0. The cursor math below reads the full rendered row, so
        // the indent is accounted for automatically.
        let renderedRows = isAligned(table, in: text)
            ? alignedRows(rows, separatorIndex: table.isHeaderless ? 0 : 1, indent: table.leadingIndent)
            : rows.map { table.leadingIndent + renderRow($0) }
        let replacement = renderedRows.joined(separator: table.newline)
        let safeRow = min(max(0, cursorRow), renderedRows.count - 1)
        var cursorOffset = table.blockRange.location
        for index in 0..<safeRow {
            cursorOffset += (renderedRows[index] as NSString).length + (table.newline as NSString).length
        }
        cursorOffset += cellContentOffset(in: renderedRows[safeRow], column: cursorColumn)

        return MarkdownBlockEdit(
            replacementRange: table.blockRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: cursorOffset, length: 0),
            tableRowOrigins: origins
        )
    }

    /// Source location inside the cell at (`row`, `column`) of the table that
    /// contains `cursorLocation`, or nil if there is no table there or the
    /// row/column is out of range. `row` is the block-relative row (header 0,
    /// separator 1, data 2+), matching the rendered editor's source row.
    static func cellCursorLocation(text: String, containing cursorLocation: Int, row: Int, column: Int) -> Int? {
        sourceCellRange(text: text, containing: cursorLocation, row: row, column: column)?.location
    }

    static func sourceCellRange(
        text: String,
        containing cursorLocation: Int,
        row: Int,
        column: Int,
        quotedTableRange: NSRange? = nil
    ) -> NSRange? {
        if let quotedTableRange {
            return quotedSourceCellRange(
                text: text,
                tableRange: quotedTableRange,
                carrier: cursorLocation,
                row: row,
                column: column
            )
        }

        guard let table = parseTableBlock(text: text, cursorLocation: cursorLocation, allowHeaderless: true)
        else { return nil }
        let source = text as NSString
        guard let range = sourceRowRange(row, in: table, source: source) else { return nil }
        guard let cell = MarkdownTableRow(source.substring(with: range)).contentRange(column: column)
        else { return nil }
        return NSRange(location: range.location + cell.location, length: cell.length)
    }

    internal static func sourceRowRange(_ row: Int, in table: TableBlock, source: NSString) -> NSRange? {
        let physicalRow = row - (table.isHeaderless ? 1 : 0)
        guard physicalRow >= 0, table.cells.indices.contains(row) else { return nil }
        var start = table.blockRange.location
        for _ in 0..<physicalRow {
            start = NSMaxRange(source.lineRange(for: NSRange(location: start, length: 0)))
        }
        var end = start
        source.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: start, length: 0))
        return NSRange(location: start, length: end - start)
    }

    /// Renders a row's cells in normalized `| a | b | c |` form.
    private static func renderRow(_ cells: [String]) -> String {
        guard !cells.isEmpty else { return "|  |" }
        let body = cells.map { " \($0) " }
            .joined(separator: "|")
        return "|" + body + "|"
    }

    private static func cellContentOffset(in renderedRow: String, column: Int) -> Int {
        MarkdownTableRow(renderedRow).contentRange(column: column)?.location ?? (renderedRow as NSString).length
    }
}
