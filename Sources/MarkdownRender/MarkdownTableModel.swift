import Foundation
import PlatformKit
import MarkdownCore

/// Pure parsing/display model for Markdown pipe tables, used by the renderer to rasterize
/// a table grid and by the editing layer (`MarkdownTableEditor`, which delegates
/// here) for cursor-relative structural edits. Foundation-only with no editing
/// or view dependency, so it lives with the renderer and is shared by both.
public enum MarkdownTableModel {
    /// A parsed Markdown pipe table block surrounding the cursor.
    public struct TableBlock {
        /// Range of the full block in the source string, excluding any trailing
        /// newline of the last line. For a headerless table this starts at the
        /// separator line — there is no header line in the source.
        public let blockRange: NSRange
        /// Cells per row, with outer-pipe empties dropped. `cells[0]` is the
        /// header, `cells[1]` the separator. For a headerless table `cells[0]`
        /// is a synthesized empty header that exists only so downstream
        /// consumers keep the uniform `[header, separator, data…]` shape; it is
        /// never written back to source (see `isHeaderless`).
        public let cells: [[String]]
        /// Index into `cells` of the row the cursor is on. Always `cells`-relative,
        /// whether the table is headed or headerless (the synthetic header, when
        /// present, is accounted for), so callers index `cells[rowIndex]` directly.
        public let rowIndex: Int
        /// Column the cursor is in, clamped to the row's cell count.
        public let columnIndex: Int
        /// Newline sequence used by the block.
        public let newline: String
        /// Leading whitespace prefix of the table's lines (e.g. the indent of a
        /// table nested in a list item). A structural-edit rebuild re-applies it
        /// rather than flattening the table to column 0.
        public let leadingIndent: String
        /// True when the source has no header line and `cells[0]` is a synthesized
        /// empty header. Structural-edit rebuilds drop `cells[0]` and the rendered
        /// grid draws no header band, so the table stays headerless in the source
        /// (see `MarkdownTableEditor.rebuildEdit`). The grid renderer keys the
        /// no-header-band presentation off this flag.
        public let isHeaderless: Bool

        public init(blockRange: NSRange, cells: [[String]], rowIndex: Int, columnIndex: Int, newline: String, leadingIndent: String = "", isHeaderless: Bool = false) {
            self.blockRange = blockRange
            self.cells = cells
            self.rowIndex = rowIndex
            self.columnIndex = columnIndex
            self.newline = newline
            self.leadingIndent = leadingIndent
            self.isHeaderless = isHeaderless
        }
    }

    public static func isTableRow(_ line: String) -> Bool {
        MarkdownTableLineClassifier.isTableLine(line)
    }

    public static func displayText(forSourceCell cell: String) -> String {
        MarkdownTableRow.displayText(forSourceCell: cell)
    }

    /// Shows authored hard breaks as editable lines while leaving code and escaped
    /// tags literal. Parsing before substitution keeps the source offsets intact.
    public static func editingText(forSourceCell cell: String, syntaxOptions: MarkdownSyntaxOptions = .default) -> String {
        MarkdownParser(syntaxOptions: syntaxOptions).textWithInlineHTMLBreaks(displayText(forSourceCell: cell))
    }

    /// A pipe table has one physical source line per row. Keep explicit visual
    /// breaks in a cell as Markdown-compatible inline HTML.
    public static func sourceCell(forEditingText text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count > 1 else { return sourceCell(forDisplayText: text) }
        var display = ""
        for (index, line) in lines.enumerated() {
            display += line
            if index + 1 < lines.count {
                // Protect the generated tag from the line's literal terminal
                // backslashes. Table-level pipe escaping is applied afterward.
                let trailingSlashes = line.utf8.reversed().prefix { $0 == 0x5C }.count
                display += String(repeating: "\\", count: trailingSlashes) + "<br>"
            }
        }
        return sourceCell(forDisplayText: display)
    }

    /// The inverse of `displayText`: turns a cell's DISPLAY text back into source
    /// for storage. A pipe is escaped (an unescaped `|` would split the cell); a
    /// backslash is escaped only when leaving it single would let `displayText`
    /// misread it as escaping the next character (when followed by `|` or `\`).
    /// Doubling EVERY backslash instead turns a hand-authored `\*` (an escaped
    /// asterisk) into `\\*` (an escaped backslash + emphasis), changing the
    /// cell's rendered markdown on every edit.
    public static func sourceCell(forDisplayText display: String) -> String {
        guard display.utf8.contains(where: { $0 == 0x5C || $0 == 0x7C }) else { return display }
        let scalars = display.unicodeScalars
        var result = ""
        result.reserveCapacity(display.utf8.count)
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            scalars.formIndex(after: &index)
            if scalar == "|" || (scalar == "\\" && index < scalars.endIndex && (scalars[index] == "|" || scalars[index] == "\\")) {
                result.append("\\")
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// Identifies the contiguous run of table lines surrounding `cursorLocation`
    /// and splits each into cells. See `MarkdownTableEditor.parseTableBlock` for
    /// the `allowHeaderless` contract.
    public static func parseTableBlock(text: String, cursorLocation: Int, allowHeaderless: Bool = false) -> TableBlock? {
        let source = text as NSString
        guard cursorLocation >= 0, cursorLocation <= source.length else { return nil }

        let safeLocation = min(cursorLocation, max(0, source.length - 1))
        let cursorLineRange = source.lineRange(for: NSRange(location: safeLocation, length: 0))
        // Use the continuation-lenient classifier for the extent scan: an
        // all-empty `|  |  |` row (e.g. a freshly inserted blank row, or a
        // cleared single-content cell) is a valid data row WITHIN a table, so the
        // scan must span it rather than stop — otherwise the block excludes the
        // rows past it. A lone empty row that is not part of a real table still
        // fails the `lines.count >= 2` + separator validation below and returns
        // nil. This mirrors the parser's `appendDataRows`, keeping the editing
        // model and the rendered block in lockstep (`MarkdownTableLineParityTests`).
        guard MarkdownTableLineClassifier.isTableContinuationLine(source.substring(with: cursorLineRange)) else { return nil }

        var firstLineRange = cursorLineRange
        while firstLineRange.location > 0 {
            let previous = source.lineRange(for: NSRange(location: firstLineRange.location - 1, length: 0))
            guard MarkdownTableLineClassifier.isTableContinuationLine(source.substring(with: previous)) else { break }
            firstLineRange = previous
        }

        var lines: [String] = []
        var ranges: [NSRange] = []
        var offset = firstLineRange.location
        while offset < source.length {
            let range = source.lineRange(for: NSRange(location: offset, length: 0))
            let line = source.substring(with: range)
            guard MarkdownTableLineClassifier.isTableContinuationLine(line) else { break }
            ranges.append(range)
            lines.append(line)
            offset = NSMaxRange(range)
        }
        guard lines.count >= 2 else { return nil }
        let rows = lines.map(MarkdownTableRow.init)
        let cells = rows.map(\.cells)
        // A pipe in preceding prose does not make it the header. Match the
        // parser's first valid header/separator pair or delimiter-first table.
        for start in 0..<(lines.count - 1) {
            let headed = isSeparatorCells(cells[start + 1])
                && cells[start].count == cells[start + 1].count
                && MarkdownTableLineClassifier.isTableLine(lines[start])
            let headerless = !headed && isSeparatorCells(cells[start])
                && MarkdownTableLineClassifier.isTableLine(lines[start + 1])
            guard headed || headerless else { continue }
            guard !headerless || allowHeaderless, cursorLineRange.location >= ranges[start].location,
                  let current = ranges.firstIndex(of: cursorLineRange) else { return nil }

            let blockStart = ranges[start].location
            let blockEnd = ranges[ranges.count - 1].location + rows[rows.count - 1].contentEnd
            var tableCells = Array(cells[start...])
            if headerless { tableCells.insert(Array(repeating: "", count: cells[start].count), at: 0) }
            return TableBlock(
                blockRange: NSRange(location: blockStart, length: blockEnd - blockStart),
                cells: tableCells, rowIndex: current - start + (headerless ? 1 : 0),
                columnIndex: rows[current].column(at: cursorLocation - ranges[current].location),
                newline: tableNewline(in: [lines[start]]),
                leadingIndent: String(lines[start].prefix { $0 == " " || $0 == "\t" }),
                isHeaderless: headerless
            )
        }
        return nil
    }

    public static func splitCells(_ line: String) -> [String] {
        MarkdownTableRow(line).cells
    }

    public static func isSeparatorCells(_ cells: [String]) -> Bool {
        guard !cells.isEmpty else { return false }
        var sawDash = false
        for cell in cells {
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return false }
            var body = trimmed
            if body.hasPrefix(":") { body.removeFirst() }
            if body.hasSuffix(":") { body.removeLast() }
            guard !body.isEmpty, body.allSatisfy({ $0 == "-" }) else { return false }
            sawDash = true
        }
        return sawDash
    }

    public static func tableNewline(in lines: [String]) -> String {
        for line in lines {
            if let last = line.last, last.isNewline { return String(last) }
        }
        return "\n"
    }

    /// Splits `text` into lines keeping each line's trailing newline sequence.
    public static func splitLinesPreservingEndings(_ text: String) -> [String] {
        let source = text as NSString
        var lines: [String] = []
        var start = 0
        while start < source.length {
            let range = source.lineRange(for: NSRange(location: start, length: 0))
            lines.append(source.substring(with: range))
            start = NSMaxRange(range)
        }
        return lines
    }
}
