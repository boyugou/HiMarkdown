import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownTableEditor {
    /// Reformats the table around the cursor so every column is padded to a
    /// uniform width, producing aligned `|` borders in the source. Column
    /// alignment encoded in the separator row (`:---`, `:---:`, `---:`) is
    /// preserved, and the separator dashes grow to match the column width.
    /// Returns `nil` outside a table. The caret stays in its cell.
    static func reflowEdit(text: String, selectedRange: NSRange, cell: StructuralCell? = nil) -> MarkdownBlockEdit? {
        guard let table = structuralTable(text: text, selectedRange: selectedRange, cell: cell),
              table.cells.count >= 2 else {
            return nil
        }

        // Reflow renders `cells` directly (it does not route through
        // `rebuildEdit`), so drop the synthetic empty header for a headerless
        // table here or it would be padded into a real blank header line. The
        // separator then sits at index 0, and the cursor's `cells`-relative row
        // rebases down by one to match the trimmed array.
        let cells = table.isHeaderless ? Array(table.cells.dropFirst()) : table.cells
        let separatorIndex = table.isHeaderless ? 0 : 1
        let cursorBaseRow = table.isHeaderless ? table.rowIndex - 1 : table.rowIndex

        let columnCount = cells.map(\.count).max() ?? 0
        guard columnCount > 0 else { return nil }
        let renderedRows = alignedRows(cells, separatorIndex: separatorIndex, indent: table.leadingIndent)

        let replacement = renderedRows.joined(separator: table.newline)
        let cursorRow = min(max(0, cursorBaseRow), renderedRows.count - 1)
        let cursorColumn = min(max(0, table.columnIndex), columnCount - 1)
        var cursorOffset = table.blockRange.location
        for index in 0..<cursorRow {
            cursorOffset += (renderedRows[index] as NSString).length + (table.newline as NSString).length
        }
        cursorOffset += MarkdownTableRow(renderedRows[cursorRow]).contentRange(column: cursorColumn)?.location ?? 0

        return MarkdownBlockEdit(
            replacementRange: table.blockRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: cursorOffset, length: 0),
            tableRowOrigins: renderedRows.indices.map(Optional.some)
        )
    }

    /// Whether the author, a formatter or this editor padded the table so that
    /// its columns line up in the source.
    internal static func isAligned(_ table: TableBlock, in text: String) -> Bool {
        let cells = table.isHeaderless ? Array(table.cells.dropFirst()) : table.cells
        return alignedRows(cells, separatorIndex: table.isHeaderless ? 0 : 1, indent: table.leadingIndent)
            .joined(separator: table.newline)
            .isLiterallyEqual(to: (text as NSString).substring(with: table.blockRange))
    }

    /// The rows as they are in the source, each cell padded to the width of its column.
    internal static func alignedRows(_ cells: [[String]], separatorIndex: Int, indent: String) -> [String] {
        let columnCount = cells.map(\.count).max() ?? 0
        let alignments = (0..<columnCount).map { column -> MarkdownColumnAlignment in
            column < cells[separatorIndex].count ? separatorAlignment(cells[separatorIndex][column]) : .none
        }
        // Column widths are measured in display columns (East Asian wide
        // characters count as two), so a table mixing CJK and ASCII text lines
        // its `|` borders up in a monospaced font instead of looking ragged.
        let widths = (0..<columnCount).map { column -> Int in
            var width = 3
            for (rowIndex, row) in cells.enumerated() where rowIndex != separatorIndex {
                if column < row.count { width = max(width, displayWidth(row[column])) }
            }
            return width
        }

        return cells.indices.map { rowIndex in
            let padded = (0..<columnCount).map { column -> String in
                if rowIndex == separatorIndex {
                    return separatorDashes(alignment: alignments[column], width: widths[column])
                }
                let value = column < cells[rowIndex].count ? cells[rowIndex][column] : ""
                return value + String(repeating: " ", count: max(0, widths[column] - displayWidth(value)))
            }
            return indent + "| " + padded.joined(separator: " | ") + " |"
        }
    }

    /// The monospaced display width of `text`, counting East Asian wide
    /// characters (CJK ideographs, kana, Hangul, full-width forms, CJK
    /// symbols/punctuation) as two columns and everything else as one.
    static func displayWidth(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { $0 + (isWide($1) ? 2 : 1) }
    }

    private static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x115F,    // Hangul Jamo
             0x2E80...0x303E,    // CJK radicals, Kangxi, CJK symbols & punctuation
             0x3041...0x33FF,    // Hiragana, Katakana, CJK symbols, enclosed CJK
             0x3400...0x4DBF,    // CJK Extension A
             0x4E00...0x9FFF,    // CJK Unified Ideographs
             0xA000...0xA4CF,    // Yi
             0xAC00...0xD7A3,    // Hangul Syllables
             0xF900...0xFAFF,    // CJK Compatibility Ideographs
             0xFE30...0xFE4F,    // CJK Compatibility Forms
             0xFF00...0xFF60,    // Fullwidth Forms
             0xFFE0...0xFFE6,    // Fullwidth signs
             0x1F300...0x1FAFF,  // Emoji & pictographs
             0x20000...0x3FFFD:  // CJK Extension B+ / supplementary ideographs
            return true
        default:
            return false
        }
    }

    private static func separatorAlignment(_ cell: String) -> MarkdownColumnAlignment {
        let trimmed = cell.trimmingCharacters(in: .whitespaces)
        let left = trimmed.hasPrefix(":")
        let right = trimmed.hasSuffix(":")
        if left && right { return .center }
        if left { return .left }
        if right { return .right }
        return .none
    }

    private static func separatorDashes(alignment: MarkdownColumnAlignment, width: Int) -> String {
        let total = max(width, alignment == .center ? 3 : 3)
        switch alignment {
        case .none:
            return String(repeating: "-", count: total)
        case .left:
            return ":" + String(repeating: "-", count: total - 1)
        case .right:
            return String(repeating: "-", count: total - 1) + ":"
        case .center:
            return ":" + String(repeating: "-", count: total - 2) + ":"
        }
    }
}
