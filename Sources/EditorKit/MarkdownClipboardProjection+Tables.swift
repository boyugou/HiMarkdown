import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownClipboardProjection {
    /// Like the rendered grid, a ragged table is as wide as its widest row.
    func tableDimensions(at index: Int) -> (columns: Int, end: Int) {
        var start = index
        while start > 0, blocks[start - 1].kind.isTableRowKind { start -= 1 }
        var end = start
        var columns = 0
        while end < blocks.count, blocks[end].kind.isTableRowKind {
            let block = blocks[end]
            columns = max(columns, MarkdownTableRow(source.substring(with: block.sourceRange)).cellRanges.count)
            end += 1
        }
        return (columns, end)
    }

    func tableRowAsPlainText(_ block: MarkdownBlock, selected: NSRange, columns: Int) -> String {
        let raw = source.substring(with: block.sourceRange)
        let row = MarkdownTableRow(raw)
        let local = NSRange(location: selected.location - block.sourceRange.location, length: selected.length)
        let includesDelimiter = selected == block.sourceRange || row.cellRanges.dropFirst().contains {
            NSLocationInRange($0.location - 1, local)
        }
        var result = ""
        for column in row.cellRanges.indices {
            let rawRange = row.cellRanges[column]
            if column > 0, NSLocationInRange(rawRange.location - 1, local) { result.append("\t") }
            guard let content = row.contentRange(column: column) else { continue }
            let part = NSIntersectionRange(content, local)
            guard part.length > 0 else { continue }
            let cell = (raw as NSString).substring(with: content)
            let display = MarkdownTableModel.displayText(forSourceCell: cell)
            let relative = NSRange(location: part.location - content.location, length: part.length)
            let displaySelection = part == content
                ? NSRange(location: 0, length: display.utf16.count)
                : displayRange(relative, in: cell)
            let value = inlineText(display, selection: displaySelection)
            result += includesDelimiter ? MarkdownTabSeparatedText.escapedField(value) : value
        }
        if selected == block.sourceRange {
            result += String(repeating: "\t", count: max(0, columns - max(1, row.cellRanges.count)))
        }
        return result
    }

    /// The grid consumes a backslash before a literal pipe or backslash. Map a
    /// partial source selection onto that display text before stripping styles.
    private func displayRange(_ range: NSRange, in cell: String) -> NSRange {
        let ns = cell as NSString
        var start = range.location
        var end = NSMaxRange(range)
        var offset = 0
        while offset < NSMaxRange(range), offset + 1 < ns.length {
            if ns.character(at: offset) == 0x5C, [0x7C, 0x5C].contains(ns.character(at: offset + 1)) {
                if offset < range.location { start -= 1 }
                end -= 1
                offset += 2
            } else { offset += 1 }
        }
        return NSRange(location: start, length: end - start)
    }
}
