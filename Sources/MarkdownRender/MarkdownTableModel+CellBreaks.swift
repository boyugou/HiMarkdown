import Foundation
import MarkdownCore

public extension MarkdownTableModel {
    static func sourceCell(forEditingText text: String) -> String {
        sourceCell(forEditingText: text, preservingBreaksIn: "")
    }

    /// Keeps a cell's visual breaks on one physical source line. Retained
    /// break spellings carry forward by position or unchanged boundary lines.
    static func sourceCell(
        forEditingText text: String,
        preservingBreaksIn original: String,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count > 1 else { return sourceCell(forDisplayText: text) }
        let tags = retainedBreakTags(from: original, editedLines: lines, syntaxOptions: syntaxOptions)
        var display = ""
        for (index, line) in lines.enumerated() {
            display += line
            if index + 1 < lines.count {
                // Protect the tag from the line's literal terminal backslashes.
                let trailingSlashes = terminalBackslashCount(in: line)
                display += String(repeating: "\\", count: trailingSlashes) + (tags[index] ?? "<br>")
            }
        }
        return sourceCell(forDisplayText: display)
    }

    /// Projects a draft selection onto the committed cell. Only actual draft
    /// newlines expand to tags. A typed `<br>` is still four input characters.
    static func sourceOffset(forEditingOffset offset: Int, in cell: String, draft: String) -> Int {
        let display = displayText(forSourceCell: cell) as NSString
        var remaining = max(0, offset)
        var draftStart = draft.startIndex
        var displayStart = 0
        while let newline = draft[draftStart...].firstIndex(where: \.isNewline) {
            let line = draft[draftStart..<newline]
            let lineLength = line.utf16.count
            if remaining <= lineLength { break }
            // The encoder duplicates the line's terminal slashes before its
            // break tag. Skip those extra slashes and the actual stored tag.
            let tagStart = displayStart + lineLength + terminalBackslashCount(in: line)
            guard tagStart < display.length, display.character(at: tagStart) == 0x3C else { break }
            let tagTail = NSRange(location: tagStart, length: display.length - tagStart)
            let end = display.range(of: ">", options: .literal, range: tagTail)
            guard end.location != NSNotFound else { break }
            let next = draft.index(after: newline)
            remaining = max(0, remaining - lineLength - draft[newline..<next].utf16.count)
            displayStart = NSMaxRange(end)
            draftStart = next
        }
        return MarkdownTableRow.sourceOffset(forDisplayOffset: displayStart + remaining, in: cell)
    }

    /// Invert the projection for a caret coming from Source Code Mode.
    /// The interior of an HTML break is editable only as source. Escaped
    /// tags and tags inside code retain their literal character offsets.
    static func editingOffset(
        forSourceOffset offset: Int, in cell: String, syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> Int? {
        guard let location = MarkdownTableRow.displayOffset(forSourceOffset: offset, in: cell) else { return nil }
        guard cell.utf8.contains(0x3C) else { return location }
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        var result = location
        for (range, replacement) in parser.inlineHTMLBreakReplacements(in: displayText(forSourceCell: cell)) {
            if location <= range.location { break }
            if location < NSMaxRange(range) {
                // The draft has one backslash for each pair before the tag.
                return location - range.location < replacement.utf16.count ? result : nil
            }
            result -= range.length - replacement.utf16.count
        }
        return result
    }

    private static func terminalBackslashCount(in line: Substring) -> Int {
        line.utf8.reversed().prefix { $0 == 0x5C }.count
    }

    private static func retainedBreakTags(
        from original: String,
        editedLines: [Substring],
        syntaxOptions: MarkdownSyntaxOptions
    ) -> [Int: String] {
        let breakCount = editedLines.count - 1
        guard original.utf8.contains(0x3C) else { return [:] }
        let display = displayText(forSourceCell: original)
        let replacements = MarkdownParser(syntaxOptions: syntaxOptions).inlineHTMLBreakReplacements(in: display)
        guard !replacements.isEmpty else { return [:] }
        let source = display as NSString
        let originalTags = replacements.map {
            String(source.substring(with: $0.range).drop { $0 == "\\" })
        }
        if originalTags.count == breakCount {
            return Dictionary(uniqueKeysWithValues: originalTags.enumerated().map { ($0.offset, $0.element) })
        }

        // New or removed lines change the tag indexes. Anchor the spellings
        // to the unchanged lines at either end of the edited cell.
        let previous = NSMutableString(string: display)
        for (range, replacement) in replacements.reversed() {
            previous.replaceCharacters(in: range, with: replacement)
        }
        let previousLines = (previous as String).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var tags: [Int: String] = [:]
        let limit = min(originalTags.count, breakCount)
        var head = 0
        while head < limit, previousLines[head].utf8.elementsEqual(editedLines[head].utf8) {
            tags[head] = originalTags[head]
            head += 1
        }
        var tail = 0
        while head + tail < limit,
              previousLines[previousLines.count - 1 - tail].utf8
                  .elementsEqual(editedLines[editedLines.count - 1 - tail].utf8) {
            tags[breakCount - 1 - tail] = originalTags[originalTags.count - 1 - tail]
            tail += 1
        }
        return tags
    }
}
