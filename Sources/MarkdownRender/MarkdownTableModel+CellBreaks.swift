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
                let trailingSlashes = line.utf8.reversed().prefix { $0 == 0x5C }.count
                display += String(repeating: "\\", count: trailingSlashes) + (tags[index] ?? "<br>")
            }
        }
        return sourceCell(forDisplayText: display)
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
              previousLines[previousLines.count - 1 - tail].utf8.elementsEqual(editedLines[editedLines.count - 1 - tail].utf8) {
            tags[breakCount - 1 - tail] = originalTags[originalTags.count - 1 - tail]
            tail += 1
        }
        return tags
    }
}
