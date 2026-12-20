import Foundation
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
        var rows = rowXML(pad(headerCells, to: columnCount), alignments: alignments, header: true)
        let (body, dataEnd) = bodyRows(from: dataStart, columnCount: columnCount, alignments: alignments)
        rows += body
        return (tableShell(rows, columnCount: columnCount), dataEnd - headerIndex)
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
        var rows = rowXML(Array(repeating: "", count: columnCount), alignments: alignments, header: true)
        let (body, dataEnd) = bodyRows(from: separatorIndex + 1, columnCount: columnCount, alignments: alignments)
        rows += body
        return (tableShell(rows, columnCount: columnCount), dataEnd - separatorIndex)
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

    private func bodyRows(
        from dataStart: Int,
        columnCount: Int,
        alignments: [MarkdownColumnAlignment]
    ) -> (String, Int) {
        var dataEnd = dataStart
        var body = ""
        while dataEnd < blocks.count, blocks[dataEnd].kind == .tableDataRow {
            let cells = pad(
                MarkdownExportTableRowSplitter.splitTableRow(substring(blocks[dataEnd].contentRange)),
                to: columnCount
            )
            body += rowXML(cells, alignments: alignments, header: false)
            dataEnd += 1
        }
        return (body, dataEnd)
    }

    private func tableShell(_ rows: String, columnCount: Int) -> String {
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
        return """
        <w:tbl><w:tblPr><w:tblW w:w="0" w:type="auto"/><w:tblBorders>\(borders)</w:tblBorders>\
        <w:tblLook w:val="04A0" w:firstRow="1" w:lastRow="0" w:firstColumn="1" w:lastColumn="0" w:noHBand="0" w:noVBand="1"/>\
        </w:tblPr>\(grid)\(rows)</w:tbl>
        """
    }

    private func rowXML(_ cells: [String], alignments: [MarkdownColumnAlignment], header: Bool) -> String {
        var row = "<w:tr>"
        for (columnIndex, cell) in cells.enumerated() {
            let justification = self.justification(alignments, columnIndex)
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

    private func justification(_ alignments: [MarkdownColumnAlignment], _ columnIndex: Int) -> String {
        guard columnIndex < alignments.count else { return "" }
        switch alignments[columnIndex] {
        case .none, .left: return ""
        case .center: return "<w:jc w:val=\"center\"/>"
        case .right: return "<w:jc w:val=\"right\"/>"
        }
    }

    private func pad(_ cells: [String], to count: Int) -> [String] {
        cells.count >= count ? cells : cells + Array(repeating: "", count: count - cells.count)
    }
}
