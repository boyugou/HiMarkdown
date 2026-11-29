import Foundation
import MarkdownCore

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
        let line = lineContentString(source, lineRange)
        guard let markerLength = listMarkerPrefixLength(in: line) else { return nil }

        // Only fire when the caret sits exactly at the content start (right after
        // the marker prefix), so backspace inside the text deletes normally.
        let contentStart = lineRange.location + markerLength
        guard selectedRange.location == contentStart else { return nil }

        let leading = leadingWhitespaceLength(line)
        if leading > 0 {
            // Nested: outdent one level (mirrors the empty-item Return outdent).
            let removal = (leading >= 2 && line.hasPrefix("  ")) ? 2 : 1
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: lineRange.location, length: removal),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: selectedRange.location - removal, length: 0)
            )
        }
        // Top level: drop the marker run -> plain line.
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: lineRange.location, length: markerLength),
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: lineRange.location, length: 0)
        )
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
