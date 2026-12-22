import AppKit
import MarkdownRender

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
    let alignment: NSTextAlignment
    /// The first column is at the right edge, so the next cell is to the left.
    var tableStartsAtRight = false
    var horizontalPadding = MarkdownTableGridLayout.defaultCellPadX
    /// Resizing can replace the drawn grid with literal source while the field
    /// still holds a draft. Keep the original quoted interval for its commit.
    var quotedSourceRange: NSRange? = nil

    func sourceRange(in text: String, lengthChange: Int = 0) -> NSRange? {
        let quotedRange = quotedSourceRange.map { NSRange(location: $0.location, length: $0.length + lengthChange) }
        return MarkdownTableEditor.sourceCellRange(
            text: text,
            containing: carrierLocation,
            row: sourceRow,
            column: column,
            quotedTableRange: quotedRange
        )
    }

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
