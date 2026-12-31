import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// Inserts a new empty row (matching the current row's column count) above
    /// or below the data row the cursor sits on.
    static func insertRowEdit(
        text: String,
        selectedRange: NSRange,
        below: Bool,
        cell: StructuralCell? = nil
    ) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell) else {
            return nil
        }

        return insertRowEdit(in: table, text: text, below: below)
    }

    internal static func insertRowEdit(in table: TableBlock, text: String, below: Bool) -> MarkdownBlockEdit? {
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
        var origins = table.cells.indices.map(Optional.some)
        origins.insert(nil, at: insertIndex)
        return rebuildEdit(
            text: text,
            table: table,
            rows: rows,
            cursorRow: insertIndex,
            cursorColumn: 0,
            rowOrigins: origins
        )
    }

    /// Inserts a new empty column before or after the cursor's column.
    static func insertColumnEdit(
        text: String,
        selectedRange: NSRange,
        after: Bool,
        cell: StructuralCell? = nil
    ) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell) else {
            return nil
        }

        let insertColumn = after ? table.columnIndex + 1 : table.columnIndex
        var rows = table.cells
        for index in rows.indices {
            rows[index].insert(index == 1 ? "---" : "", at: min(insertColumn, rows[index].count))
        }
        return rebuildEdit(text: text, table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: insertColumn)
    }

    /// Deletes the data row the cursor is on.
    static func deleteRowEdit(text: String, selectedRange: NSRange, cell: StructuralCell? = nil) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell),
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
        let origins = table.cells.indices.filter { $0 != table.rowIndex }.map(Optional.some)
        return rebuildEdit(
            text: text,
            table: table,
            rows: rows,
            cursorRow: cursorRow,
            cursorColumn: 0,
            rowOrigins: origins
        )
    }

    /// Deletes the column the cursor is in from every row of the table.
    static func deleteColumnEdit(
        text: String,
        selectedRange: NSRange,
        cell: StructuralCell? = nil
    ) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell) else {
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
        return rebuildEdit(
            text: text,
            table: table,
            rows: rows,
            cursorRow: table.rowIndex,
            cursorColumn: min(target, max(0, newWidest - 1))
        )
    }

    /// Sets the alignment of the column the cursor is in by rewriting that
    /// column's table separator cell.
    static func setColumnAlignmentEdit(
        text: String,
        selectedRange: NSRange,
        alignment: MarkdownColumnAlignment,
        cell: StructuralCell? = nil
    ) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell),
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
        return rebuildEdit(text: text, table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: column)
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
