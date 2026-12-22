import Foundation
import MarkdownCore

extension MarkdownRTFExporter.Renderer {
    /// Renders a Markdown pipe table beginning with a header row at `headerIndex` into
    /// real RTF table rows (`\trowd … \cell … \row`), returning the RTF and the
    /// number of blocks consumed. The header row is bold; data rows follow.
    /// Column widths are evenly divided across a nominal text width.
    func renderTable(_ source: NSString, _ ordered: [MarkdownBlock], headerIndex: Int) -> (rtf: String, consumed: Int) {
        let header = ordered[headerIndex]
        let headerCells = splitRow(substring(source, header.contentRange))
        let alignments = header.columnAlignments ?? []

        var dataStart = headerIndex + 1
        if dataStart < ordered.count, ordered[dataStart].kind == .tableSeparatorRow {
            dataStart += 1
        }
        // Widen to the widest row (header or any data row) so an over-full row
        // yields the same uniform grid the editor draws (`MarkdownTableGridLayout`
        // takes `rows.map(\.count).max()`) instead of dropping the extra cells.
        let columnCount = max(headerCells.count, maxDataRowCellCount(source, ordered, from: dataStart))
        let (rows, dataEnd) = tableRows(
            source, ordered, header: pad(headerCells, to: columnCount), from: dataStart,
            columnCount: columnCount, alignments: alignments
        )
        // Reset paragraph state after the table so the next block is not
        // mistakenly treated as another cell.
        return (rows + "\\pard\\sa120\n", dataEnd - headerIndex)
    }

    /// Renders a headerless table (a separator row at `separatorIndex` followed
    /// by data rows). Emits the data rows as table rows with no bold header.
    func renderHeaderlessTable(
        _ source: NSString,
        _ ordered: [MarkdownBlock],
        separatorIndex: Int
    ) -> (rtf: String, consumed: Int) {
        let separator = ordered[separatorIndex]
        let alignments = separator.columnAlignments ?? []
        let columnCount = max(
            alignments.count,
            splitRow(substring(source, separator.contentRange)).count,
            maxDataRowCellCount(source, ordered, from: separatorIndex + 1)
        )
        let (rows, dataEnd) = tableRows(
            source, ordered, header: nil, from: separatorIndex + 1,
            columnCount: columnCount, alignments: alignments
        )
        return (rows + "\\pard\\sa120\n", dataEnd - separatorIndex)
    }

    private func tableRows(
        _ source: NSString, _ ordered: [MarkdownBlock], header: [String]?, from dataStart: Int,
        columnCount: Int, alignments: [MarkdownColumnAlignment]
    ) -> (rtf: String, end: Int) {
        let dataEnd = runOf(ordered, from: dataStart) { $0.kind == .tableDataRow }
        let body = ordered[dataStart..<dataEnd].map {
            pad(splitRow(substring(source, $0.contentRange)), to: columnCount)
        }
        let rows = (header.map { [$0] } ?? []) + body
        let startsAtRight = MarkdownWritingDirection.ofTable(rows) == .rightToLeft
        let rtf = rows.enumerated().map { index, cells in
            tableRow(
                cells, columnCount: columnCount, alignments: alignments,
                bold: header != nil && index == 0, startsAtRight: startsAtRight
            )
        }
        return (rtf.joined(), dataEnd)
    }

    /// One RTF table row: a `\trowd` definition declaring each cell's right
    /// boundary, then a paragraph per cell terminated by `\cell`, closed with
    /// `\row`.
    private func tableRow(
        _ cells: [String],
        columnCount: Int,
        alignments: [MarkdownColumnAlignment],
        bold: Bool,
        startsAtRight: Bool
    ) -> String {
        let total = 9000   // twips of usable row width
        let width = columnCount > 0 ? total / columnCount : total
        var definition = "\\trowd" + (startsAtRight ? "\\rtlrow" : "") + "\\trgaph80"
        for column in 1...max(1, columnCount) {
            definition += "\\clbrdrt\\brdrs\\clbrdrl\\brdrs\\clbrdrb\\brdrs\\clbrdrr\\brdrs\\cellx\(width * column)"
        }
        var body = String()
        for column in 0..<max(1, columnCount) {
            let cell = column < cells.count ? cells[column] : ""
            let align = column < alignments.count ? alignments[column] : .none
            let content = renderInlineMarkdown(cell)
            body += "\\pard\\intbl" + alignmentControl(align, startsAtRight: startsAtRight) + " "
            body += bold ? group("\\b ", content) : content
            body += "\\cell "
        }
        return definition + "\n" + body + "\\row\n"
    }

    private func alignmentControl(_ alignment: MarkdownColumnAlignment, startsAtRight: Bool) -> String {
        switch alignment {
        case .none: return startsAtRight ? "\\qr" : "\\ql"
        case .left: return "\\ql"
        case .center: return "\\qc"
        case .right: return "\\qr"
        }
    }

    private func pad(_ cells: [String], to count: Int) -> [String] {
        cells.count >= count ? cells : cells + Array(repeating: "", count: count - cells.count)
    }

    /// Largest cell count among the contiguous `.tableDataRow` run at `dataStart`
    /// (0 when none), so the grid widens to its widest row like the editor.
    private func maxDataRowCellCount(_ source: NSString, _ ordered: [MarkdownBlock], from dataStart: Int) -> Int {
        var maxCount = 0
        var i = dataStart
        while i < ordered.count, ordered[i].kind == .tableDataRow {
            maxCount = max(maxCount, splitRow(substring(source, ordered[i].contentRange)).count)
            i += 1
        }
        return maxCount
    }

    /// Splits a table row on unescaped `|`. A `\|` is a literal pipe; the
    /// backslash is dropped and the pipe kept.
    private func splitRow(_ row: String) -> [String] {
        var trimmed = row.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|"), !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in trimmed {
            if escaped {
                if character != "|" { current.append("\\") }
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}
