import Foundation
import MarkdownCore

struct MarkdownHTMLTableRenderer {
    let nsSource: NSString
    let renderInlineSnippet: (String) -> String

    func renderTable(blocks: [MarkdownBlock], headerIndex: Int) -> (String, Int) {
        let header = blocks[headerIndex]
        let headerCells = MarkdownExportTableRowSplitter.splitTableRow(safeSubstring(header.contentRange))
        let alignments = header.columnAlignments ?? []

        var dataStart = headerIndex + 1
        if dataStart < blocks.count, blocks[dataStart].kind == .tableSeparatorRow {
            dataStart += 1
        }
        // The grid is as wide as its widest row (header or any data row), and
        // every row is padded to that width — matching the editor's grid
        // (`MarkdownTableGridLayout` takes `rows.map(\.count).max()`), so an
        // over-full row makes the export the same uniform shape the user sees
        // rather than a ragged table. The separator row is excluded from the
        // count exactly as the editor drops it before measuring.
        let columnCount = max(headerCells.count, maxDataRowCellCount(blocks: blocks, dataStart: dataStart))
        let headerHTML = rowHTML(padCells(headerCells, to: columnCount), tag: "th", alignments: alignments)
        let (body, dataEnd) = bodyHTML(
            blocks: blocks,
            dataStart: dataStart,
            columnCount: columnCount,
            alignments: alignments
        )
        return ("<table><thead>\(headerHTML)</thead><tbody>\(body)</tbody></table>", dataEnd - headerIndex)
    }

    /// Renders a headerless table (a separator row at `separatorIndex` followed
    /// by data rows, no header line). Emits a `<thead>` of empty cells so the
    /// column structure and alignment match the data rows. Returns the HTML and
    /// the number of blocks consumed.
    func renderHeaderlessTable(blocks: [MarkdownBlock], separatorIndex: Int) -> (String, Int) {
        let separator = blocks[separatorIndex]
        let alignments = separator.columnAlignments ?? []
        // Widest of the separator and every data row, so an over-full data row
        // widens the empty header rather than leaving a ragged grid.
        let columnCount = max(
            alignments.count,
            MarkdownExportTableRowSplitter.splitTableRow(safeSubstring(separator.contentRange)).count,
            maxDataRowCellCount(blocks: blocks, dataStart: separatorIndex + 1)
        )
        let headerHTML = rowHTML(Array(repeating: "", count: columnCount), tag: "th", alignments: alignments)
        let (body, dataEnd) = bodyHTML(
            blocks: blocks,
            dataStart: separatorIndex + 1,
            columnCount: columnCount,
            alignments: alignments
        )
        return ("<table><thead>\(headerHTML)</thead><tbody>\(body)</tbody></table>", dataEnd - separatorIndex)
    }

    /// Renders the contiguous `.tableDataRow` run starting at `dataStart` into
    /// `<tr>` rows, returning the HTML and the index just past the last row.
    private func bodyHTML(
        blocks: [MarkdownBlock], dataStart: Int, columnCount: Int, alignments: [MarkdownColumnAlignment]
    ) -> (String, Int) {
        var dataEnd = dataStart
        var body = ""
        while dataEnd < blocks.count, blocks[dataEnd].kind == .tableDataRow {
            let cells = padCells(
                MarkdownExportTableRowSplitter.splitTableRow(safeSubstring(blocks[dataEnd].contentRange)),
                to: columnCount
            )
            body += rowHTML(cells, tag: "td", alignments: alignments)
            dataEnd += 1
        }
        return (body, dataEnd)
    }

    /// Wraps `cells` in a `<tr>` of `<th>`/`<td>` elements with column alignment.
    private func rowHTML(_ cells: [String], tag: String, alignments: [MarkdownColumnAlignment]) -> String {
        var row = "<tr>"
        for (columnIndex, cell) in cells.enumerated() {
            let content = tag == "th" && cell.isEmpty ? "" : renderInlineSnippet(cell)
            row += "<\(tag)\(alignmentStyle(alignments, columnIndex))>\(content)</\(tag)>"
        }
        return row + "</tr>"
    }

    /// The largest cell count among the contiguous `.tableDataRow` run starting
    /// at `dataStart` (0 when there are none). Used so the grid widens to its
    /// widest row, matching the editor.
    private func maxDataRowCellCount(blocks: [MarkdownBlock], dataStart: Int) -> Int {
        var maxCount = 0
        var i = dataStart
        while i < blocks.count, blocks[i].kind == .tableDataRow {
            maxCount = max(
                maxCount,
                MarkdownExportTableRowSplitter.splitTableRow(safeSubstring(blocks[i].contentRange)).count
            )
            i += 1
        }
        return maxCount
    }

    private func safeSubstring(_ range: NSRange) -> String {
        let location = max(0, range.location)
        let length = max(0, min(range.length, nsSource.length - location))
        guard location <= nsSource.length, length > 0 else { return "" }
        return nsSource.substring(with: NSRange(location: location, length: length))
    }

    /// Returns the ` style="text-align:..."` attribute for a column, or an
    /// empty string when the column has no explicit alignment or is undeclared.
    private func alignmentStyle(_ alignments: [MarkdownColumnAlignment], _ columnIndex: Int) -> String {
        guard columnIndex < alignments.count else { return "" }
        switch alignments[columnIndex] {
        case .none: return ""
        case .left: return " style=\"text-align:left\""
        case .center: return " style=\"text-align:center\""
        case .right: return " style=\"text-align:right\""
        }
    }

    private func padCells(_ cells: [String], to count: Int) -> [String] {
        if cells.count >= count { return cells }
        return cells + Array(repeating: "", count: count - cells.count)
    }
}
