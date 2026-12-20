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
        guard source.rangeOfCharacter(from: nonWhitespace, options: [], range: trailing).location == NSNotFound
        else { return nil }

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
    static func paragraphAfterTableBeforeFollowingBlock(
        in source: NSString,
        tableRange: NSRange
    ) -> MarkdownBlockEdit? {
        guard tableRange.length > 0, isValidSelectionRange(tableRange, in: source) else { return nil }
        let lastRow = source.lineRange(for: NSRange(location: NSMaxRange(tableRange) - 1, length: 0))
        let rowEnd = NSMaxRange(lastRow)
        guard rowEnd < source.length else { return nil }
        let inferredNewline = MarkdownLineEndingInference.inferredNewline(
            in: source,
            lineRange: lastRow,
            insertionLocation: rowEnd
        )
        let nonWhitespace = CharacterSet(charactersIn: " \t").inverted

        func blankLineEnd(at start: Int) -> Int? {
            guard start < source.length else { return nil }
            let line = source.lineRange(for: NSRange(location: start, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
            guard NSMaxRange(content) < NSMaxRange(line),
                  source.rangeOfCharacter(from: nonWhitespace, options: [], range: content).location == NSNotFound
            else { return nil }
            return NSMaxRange(line)
        }

        let before = blankLineEnd(at: rowEnd)
        let insertion = before ?? rowEnd
        let firstAfter = blankLineEnd(at: insertion)
        let secondAfter = firstAfter.flatMap { blankLineEnd(at: $0) }
        let replacementRange = NSRange(location: insertion, length: 0)
        let newline = MarkdownLineEndingInference.separatedNewline(
            inferredNewline,
            in: source,
            replacing: replacementRange
        )
        let prefix = before == nil ? newline : ""
        let missingAfter = secondAfter != nil ? 0 : firstAfter != nil ? 1 : 2
        let suffix = String(repeating: newline, count: missingAfter)
        return MarkdownBlockEdit(
            replacementRange: replacementRange,
            replacementString: prefix + suffix,
            selectedRangeAfterEdit: NSRange(location: insertion + prefix.utf16.count, length: 0)
        )
    }

    /// Keep the cell and the following row or paragraph in one native change.
    /// The source between them stays byte-for-byte identical with mixed endings.
    static func finishTableEdit(
        in source: NSString,
        cell: MarkdownBlockEdit?,
        inserting edit: MarkdownBlockEdit
    ) -> MarkdownBlockEdit? {
        let insertion = edit.replacementRange.location
        guard edit.replacementRange.length == 0, isValidSelectionRange(edit.replacementRange, in: source),
              cell
                  .map({
                      isValidSelectionRange($0.replacementRange, in: source) && NSMaxRange($0.replacementRange) <=
                          insertion }) ??
                  true
        else { return nil }
        let start = cell?.replacementRange.location ?? insertion
        let preservedStart = cell.map { NSMaxRange($0.replacementRange) } ?? insertion
        let preserved = source.substring(with: NSRange(location: preservedStart, length: insertion - preservedStart))
        let cellReplacement = cell?.replacementString ?? ""
        let delta = cellReplacement.utf16.count - (cell?.replacementRange.length ?? 0)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: insertion - start),
            replacementString: cellReplacement + preserved + edit.replacementString,
            selectedRangeAfterEdit: NSRange(location: edit.selectedRangeAfterEdit.location + delta, length: 0)
        )
    }
}
