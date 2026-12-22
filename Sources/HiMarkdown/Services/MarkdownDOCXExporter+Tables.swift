import Foundation
import MarkdownCore
import MarkdownExport

extension MarkdownDOCXExporter.DocumentBuilder {
    /// Renders a Markdown pipe table starting at a header row into a `w:tbl`, returning the
    /// XML and the number of parser blocks consumed (header + optional separator
    /// + data rows). Header cells are bold; per-column alignment from the
    /// separator row sets each cell's paragraph justification.
    func tableXML(headerIndex: Int) -> (String, Int) {
        let header = blocks[headerIndex]
        let headerCells = MarkdownExportTableRowSplitter.splitTableRow(substring(header.contentRange))
        let alignments = header.columnAlignments ?? []
        var dataStart = headerIndex + 1
        if dataStart < blocks.count, blocks[dataStart].kind == .tableSeparatorRow {
            dataStart += 1
        }
        // Widen to the widest row (header or any data row) and pad the rest, so
        // an over-full row produces the same uniform grid the editor draws
        // (`MarkdownTableGridLayout` takes `rows.map(\.count).max()`) rather than
        // a ragged table. The separator is excluded, exactly as the editor drops it.
        let columnCount = max(headerCells.count, maxDataRowCellCount(from: dataStart))
        return table(
            header: pad(headerCells, to: columnCount), from: headerIndex, dataStart: dataStart,
            columnCount: columnCount, alignments: alignments
        )
    }

    /// Renders a headerless table (separator row followed by data rows) with an
    /// empty bold header row so the column structure matches.
    func headerlessTableXML(separatorIndex: Int) -> (String, Int) {
        let separator = blocks[separatorIndex]
        let alignments = separator.columnAlignments ?? []
        let columnCount = max(
            alignments.count,
            MarkdownExportTableRowSplitter.splitTableRow(substring(separator.contentRange)).count,
            maxDataRowCellCount(from: separatorIndex + 1)
        )
        return table(
            header: Array(repeating: "", count: columnCount), from: separatorIndex, dataStart: separatorIndex + 1,
            columnCount: columnCount, alignments: alignments
        )
    }

    /// Largest cell count among the contiguous `.tableDataRow` run at `dataStart`
    /// (0 when none), so the grid widens to its widest row like the editor.
    private func maxDataRowCellCount(from dataStart: Int) -> Int {
        var maxCount = 0
        var i = dataStart
        while i < blocks.count, blocks[i].kind == .tableDataRow {
            maxCount = max(
                maxCount,
                MarkdownExportTableRowSplitter.splitTableRow(substring(blocks[i].contentRange)).count
            )
            i += 1
        }
        return maxCount
    }

    private func table(
        header: [String], from start: Int, dataStart: Int, columnCount: Int, alignments: [MarkdownColumnAlignment]
    ) -> (String, Int) {
        let dataEnd = blocks[dataStart...].firstIndex { $0.kind != .tableDataRow } ?? blocks.count
        let body = blocks[dataStart..<dataEnd].map {
            pad(MarkdownExportTableRowSplitter.splitTableRow(substring($0.contentRange)), to: columnCount)
        }
        let startsAtRight = MarkdownWritingDirection.ofTable([header] + body) == .rightToLeft
        var rows = rowXML(header, alignments: alignments, header: true, startsAtRight: startsAtRight)
        for cells in body {
            rows += rowXML(cells, alignments: alignments, header: false, startsAtRight: startsAtRight)
        }
        return (tableShell(rows, columnCount: columnCount, startsAtRight: startsAtRight), dataEnd - start)
    }

    private func tableShell(_ rows: String, columnCount: Int, startsAtRight: Bool) -> String {
        let borders = ["top", "left", "bottom", "right", "insideH", "insideV"]
            .map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>" }
            .joined()
        // CT_Tbl requires w:tblGrid between tblPr and the rows; Word repairs
        // its absence silently but strict validators reject the part. Equal
        // placeholder widths — the auto table layout recomputes real ones.
        let grid = "<w:tblGrid>" + String(repeating: "<w:gridCol w:w=\"2000\"/>", count: max(
            1,
            columnCount
        )) + "</w:tblGrid>"
        // Word mirrors the columns itself. The cells stay in the order of the source.
        let direction = startsAtRight ? "<w:bidiVisual/>" : ""
        return """
        <w:tbl><w:tblPr>\(direction)<w:tblW w:w="0" w:type="auto"/><w:tblBorders>\(borders)</w:tblBorders>\
        <w:tblLook w:val="04A0" w:firstRow="1" w:lastRow="0" w:firstColumn="1" w:lastColumn="0" w:noHBand="0" w:noVBand="1"/>\
        </w:tblPr>\(grid)\(rows)</w:tbl>
        """
    }

    private func rowXML(
        _ cells: [String], alignments: [MarkdownColumnAlignment], header: Bool, startsAtRight: Bool
    ) -> String {
        var row = "<w:tr>"
        for (columnIndex, cell) in cells.enumerated() {
            let alignment = columnIndex < alignments.count ? alignments[columnIndex] : .none
            let justification = self.justification(alignment, cell: cell, startsAtRight: startsAtRight)
            var style = RunStyle()
            style.bold = header
            let runs = renderInlineString(cell, style: style, depth: 0)
            let pPr = (header || !justification.isEmpty)
                ? "<w:pPr>\(justification)\(header ? "<w:rPr><w:b/></w:rPr>" : "")</w:pPr>"
                : ""
            row += "<w:tc><w:tcPr><w:tcW w:w=\"0\" w:type=\"auto\"/></w:tcPr><w:p>\(pPr)\(runs)</w:p></w:tc>"
        }
        return row + "</w:tr>"
    }

    /// In a right-to-left paragraph Word reads `right` as the end of the line, which is the left edge.
    private func justification(_ alignment: MarkdownColumnAlignment, cell: String, startsAtRight: Bool) -> String {
        if alignment == .center { return "<w:jc w:val=\"center\"/>" }
        let isAtRight = alignment == .right || alignment == .none && startsAtRight
        return isAtRight == MarkdownWritingDirection.startsAtRight(cell) ? "" : "<w:jc w:val=\"right\"/>"
    }

    private func pad(_ cells: [String], to count: Int) -> [String] {
        cells.count >= count ? cells : cells + Array(repeating: "", count: count - cells.count)
    }
}
