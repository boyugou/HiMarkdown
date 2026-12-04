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
}
