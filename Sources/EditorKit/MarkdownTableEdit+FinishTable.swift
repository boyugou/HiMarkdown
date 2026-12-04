import Foundation

public extension MarkdownTableEditor {
    /// Finish a terminal table in a fresh prose paragraph. Reuse the author's
    /// existing blank lines and preserve the line ending nearest the table.
    static func paragraphAfterTerminalTable(in source: NSString, tableRange: NSRange) -> MarkdownBlockEdit? {
        guard tableRange.length > 0, isValidSelectionRange(tableRange, in: source) else { return nil }
        let line = source.lineRange(for: NSRange(location: NSMaxRange(tableRange) - 1, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        let end = source.length
        let trailing = NSRange(location: NSMaxRange(content), length: end - NSMaxRange(content))
        let nonWhitespace = CharacterSet(charactersIn: " \t\r\n").inverted
        guard source.rangeOfCharacter(from: nonWhitespace, options: [], range: trailing).location == NSNotFound else { return nil }

        let newline = MarkdownLineEndingInference.inferredNewline(in: source, lineRange: line, insertionLocation: end)
        let last = source.character(at: end - 1)
        let endsInNewline = last == 0x0A || last == 0x0D
        let replacement: String
        if endsInNewline, NSMaxRange(line) < end {
            replacement = ""
        } else if NSMaxRange(line) == NSMaxRange(content) {
            replacement = newline + newline
        } else {
            replacement = newline
        }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: end, length: 0),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: end + replacement.utf16.count, length: 0)
        )
    }

    /// Prepare a writing line between a grid and a remaining block. Keep
    /// one blank separator on either side so typing cannot change either block.
    static func paragraphAfterTableBeforeFollowingBlock(in source: NSString, tableRange: NSRange) -> MarkdownBlockEdit? {
        guard tableRange.length > 0, isValidSelectionRange(tableRange, in: source) else { return nil }
        let lastRow = source.lineRange(for: NSRange(location: NSMaxRange(tableRange) - 1, length: 0))
        let rowEnd = NSMaxRange(lastRow)
        guard rowEnd < source.length else { return nil }
        let inferredNewline = MarkdownLineEndingInference.inferredNewline(in: source, lineRange: lastRow, insertionLocation: rowEnd)
        let nonWhitespace = CharacterSet(charactersIn: " \t").inverted

        func blankLineEnd(at start: Int) -> Int? {
            guard start < source.length else { return nil }
            let line = source.lineRange(for: NSRange(location: start, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
            guard NSMaxRange(content) < NSMaxRange(line),
                  source.rangeOfCharacter(from: nonWhitespace, options: [], range: content).location == NSNotFound else { return nil }
            return NSMaxRange(line)
        }

        let before = blankLineEnd(at: rowEnd)
        let insertion = before ?? rowEnd
        let firstAfter = blankLineEnd(at: insertion)
        let secondAfter = firstAfter.flatMap { blankLineEnd(at: $0) }
        // Keep an inserted line ending distinct from both authored neighbors.
        // In mixed files, a bare CR and LF can otherwise fuse across the edit.
        let joinsPrevious = inferredNewline == "\n" && source.character(at: insertion - 1) == 0x0D
        let joinsFollowing = inferredNewline == "\r" && insertion < source.length && source.character(at: insertion) == 0x0A
        let newline = joinsPrevious || joinsFollowing ? "\r\n" : inferredNewline
        let prefix = before == nil ? newline : ""
        let missingAfter = secondAfter != nil ? 0 : firstAfter != nil ? 1 : 2
        let suffix = String(repeating: newline, count: missingAfter)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: insertion, length: 0),
            replacementString: prefix + suffix,
            selectedRangeAfterEdit: NSRange(location: insertion + prefix.utf16.count, length: 0)
        )
    }

    /// Keep the cell and its following paragraph in one native change. The
    /// source between them stays byte-for-byte identical even with mixed endings.
    static func finishTableEdit(in source: NSString, cell: MarkdownBlockEdit?, paragraph: MarkdownBlockEdit) -> MarkdownBlockEdit? {
        let insertion = paragraph.replacementRange.location
        guard paragraph.replacementRange.length == 0, isValidSelectionRange(paragraph.replacementRange, in: source),
              cell.map({ isValidSelectionRange($0.replacementRange, in: source) && NSMaxRange($0.replacementRange) <= insertion }) ?? true
        else { return nil }
        let start = cell?.replacementRange.location ?? insertion
        let preservedStart = cell.map { NSMaxRange($0.replacementRange) } ?? insertion
        let preserved = source.substring(with: NSRange(location: preservedStart, length: insertion - preservedStart))
        let cellReplacement = cell?.replacementString ?? ""
        let delta = cellReplacement.utf16.count - (cell?.replacementRange.length ?? 0)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: insertion - start),
            replacementString: cellReplacement + preserved + paragraph.replacementString,
            selectedRangeAfterEdit: NSRange(location: paragraph.selectedRangeAfterEdit.location + delta, length: 0)
        )
    }
}
