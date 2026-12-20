import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownBlockEditor {
    /// Backspace at the very start of a list item's content (caret immediately
    /// after the `- ` / `1. ` / `- [ ] ` marker): outdent one level if the item
    /// is nested, otherwise remove the marker run so the line becomes a plain
    /// paragraph. Returns nil when the caret is not at a list item's content
    /// start, so ordinary per-character deletion applies everywhere else.
    static func listMarkerBackspaceEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        guard selectedRange.length == 0, selectedRange.location > 0 else { return nil }
        let source = text as NSString
        guard selectedRange.location <= source.length else { return nil }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let quote = MarkdownBlockquote.markerRun(atLineStart: lineRange.location, in: source)
        if quote.depth > 0 {
            guard let task = taskMarker(onLineAt: selectedRange.location, in: source),
                  selectedRange.location == task.contentRange.location else { return nil }
            let start = NSMaxRange(quote.range)
            let leading = task.list.leadingLength
            // Backspace first removes indentation within the quote. A
            // top-level item becomes ordinary quoted text.
            let length = leading > 0 ? leading : task.contentRange.location - start
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: start, length: length),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location - length, length: 0
                )
            )
        }
        let line = lineContentString(source, lineRange)
        guard let markerLength = listMarkerPrefixLength(in: line) else { return nil }

        // Only fire when the caret sits exactly at the content start (right after
        // the marker prefix), so backspace inside the text deletes normally.
        let contentStart = lineRange.location + markerLength
        guard selectedRange.location == contentStart else { return nil }

        let leading = leadingWhitespaceLength(line)
        if leading > 0 {
            return MarkdownListIndentation.edit(
                in: source,
                affectedLines: lineRange,
                selection: selectedRange,
                direction: .outdent
            )
        }
        return paragraphAfterRemovingMarker(in: source, lineRange: lineRange, markerLength: markerLength)
    }

    private static func listMarkerPrefixLength(in line: String) -> Int? {
        // Task before unordered: a task line also matches the unordered marker.
        if let marker = MarkdownBlockMarkerParser.taskListMarker(in: line) { return marker.range.length }
        if let marker = MarkdownBlockMarkerParser.orderedListMarker(in: line) { return marker.range.length }
        if let marker = MarkdownBlockMarkerParser.unorderedListMarker(in: line) { return marker.range.length }
        return nil
    }

    private static func lineContentString(_ source: NSString, _ lineRange: NSRange) -> String {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location {
            let character = source.character(at: end - 1)
            if character == 0x0A || character == 0x0D { end -= 1 } else { break }
        }
        return source.substring(with: NSRange(location: lineRange.location, length: end - lineRange.location))
    }

    private static func leadingWhitespaceLength(_ line: String) -> Int {
        var count = 0
        for character in line {
            if character == " " || character == "\t" { count += 1 } else { break }
        }
        return count
    }
}
