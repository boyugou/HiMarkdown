import Foundation
import MarkdownCore
import MarkdownRender

/// Row/column reordering and sorting edits, split out of
/// `MarkdownTableEdit+StructuralEdits.swift` to keep that file under its
/// line-count ceiling (see `OpenSourceReadinessTests`).
public extension MarkdownTableEditor {
    /// Swaps the cursor's data row with the adjacent data row.
    static func moveRowEdit(text: String, selectedRange: NSRange, up: Bool) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              table.rowIndex >= 2 else {
            return nil
        }

        var rows = table.cells
        let target = up ? table.rowIndex - 1 : table.rowIndex + 1
        guard target >= 2, target < rows.count else { return nil }
        rows.swapAt(table.rowIndex, target)
        var origins = table.cells.indices.map(Optional.some)
        origins.swapAt(table.rowIndex, target)
        return rebuildEdit(table: table, rows: rows, cursorRow: target, cursorColumn: table.columnIndex, rowOrigins: origins)
    }

    /// Swaps the cursor's column with the adjacent column across every row.
    static func moveColumnEdit(text: String, selectedRange: NSRange, left: Bool) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true) else {
            return nil
        }
        // Widest-row count (the rendered column count), so a body-only column moves.
        let columnCount = table.cells.map(\.count).max() ?? 0
        let target = left ? table.columnIndex - 1 : table.columnIndex + 1
        guard target >= 0, target < columnCount else { return nil }
        var rows = table.cells
        let lo = min(table.columnIndex, target)
        let hi = max(table.columnIndex, target)
        for index in rows.indices where hi < rows[index].count {
            rows[index].swapAt(lo, hi)
        }
        return rebuildEdit(table: table, rows: rows, cursorRow: table.rowIndex, cursorColumn: target)
    }

    /// Sorts the table's data rows by the cursor's column.
    static func sortRowsEdit(text: String, selectedRange: NSRange, ascending: Bool) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              let table = parseTableBlock(text: text, cursorLocation: selectedRange.location, allowHeaderless: true),
              table.cells.count >= 4 else {
            return nil
        }

        let column = table.columnIndex
        func cell(_ row: [String]) -> String {
            (column < row.count ? row[column] : "").trimmingCharacters(in: .whitespaces)
        }

        let dataRows = table.cells.indices.dropFirst(2)
        let numeric = dataRows.allSatisfy { Double(cell(table.cells[$0])) != nil }
        let sorted = dataRows.sorted { lhs, rhs in
            let left = cell(table.cells[lhs])
            let right = cell(table.cells[rhs])
            if numeric, let l = Double(left), let r = Double(right) {
                return ascending ? l < r : l > r
            }
            let order = left.localizedCaseInsensitiveCompare(right)
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }

        var rows = table.cells
        rows.replaceSubrange(2..., with: sorted.map { table.cells[$0] })
        let origins = ([0, 1] + sorted).map(Optional.some)
        return rebuildEdit(table: table, rows: rows, cursorRow: min(max(0, table.rowIndex), rows.count - 1),
                           cursorColumn: column, rowOrigins: origins)
    }
}
