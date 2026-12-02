import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// Return inside a blockquote, depth- and content-aware:
    ///
    /// - `> > foo` continues at the same depth (`\n> > `), not flattened to
    ///   one level.
    /// - `> - item` / `> 1. one` continues the list INSIDE the quote
    ///   (`\n> - `, `\n> 2. `) instead of dropping the list marker.
    /// - An empty quoted list item peels the list marker first (back to a
    ///   plain quote line); an empty quote line outdents one `> ` level per
    ///   press, exiting the quote when the last level is removed — the same
    ///   ladder the empty nested-list Return uses.
    ///
    /// Returns nil when the line has no quote marker or the caret sits at or
    /// inside the markers (the default newline then pushes the line down).
    static func blockquoteContinuationReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        guard let run = quoteContinuationRun(in: currentLine) else { return nil }
        let nsLine = currentLine as NSString
        let runEndAbsolute = lineRange.location + run.range.length
        let remainder = nsLine.substring(from: run.range.length)
        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)

        // Inner list marker: continue or peel it, leaving the quote run alone.
        if let inner = quotedListContinuation(in: remainder) {
            let innerMarkerEndAbsolute = runEndAbsolute + inner.markerLength
            guard selectedRange.location >= innerMarkerEndAbsolute else { return nil }
            let innerContent = nsLine.substring(from: run.range.length + inner.markerLength)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if innerContent.isEmpty {
                return MarkdownBlockEdit(
                    replacementRange: NSRange(location: runEndAbsolute, length: inner.markerLength),
                    replacementString: "",
                    selectedRangeAfterEdit: NSRange(location: runEndAbsolute, length: 0)
                )
            }
            let replacement = newline + run.text + inner.nextPrefix
            let consumed = followingWhitespaceToConsume(in: source, at: selectedRange.location, lineRange: lineRange)
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: selectedRange.location, length: consumed),
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + (replacement as NSString).length,
                    length: 0
                )
            )
        }

        guard selectedRange.location >= runEndAbsolute else { return nil }
        let content = remainder.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty {
            // Outdent one level per press; removing the last level exits.
            if run.depth == 1 {
                return paragraphAfterRemovingMarker(in: source, lineRange: lineRange, markerLength: run.range.length)
            }
            let removalStart = lineRange.location + run.lastLevelStart
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: removalStart, length: run.range.length - run.lastLevelStart),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: removalStart, length: 0)
            )
        }

        let replacement = newline + run.text
        let consumed = followingWhitespaceToConsume(in: source, at: selectedRange.location, lineRange: lineRange)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: selectedRange.location, length: consumed),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    /// One space/tab directly after the caret is consumed by the break (the
    /// new line should not start with the word separator the user split at).
    private static func followingWhitespaceToConsume(
        in source: NSString,
        at location: Int,
        lineRange: NSRange
    ) -> Int {
        guard location < NSMaxRange(lineRange), location < source.length else { return 0 }
        let character = source.character(at: location)
        return character == 0x20 || character == 0x09 ? 1 : 0
    }

    /// The line's full leading quote-marker run: leading whitespace, then `>`
    /// markers each optionally followed by one space or tab (the same lenient
    /// form `blockquoteMarker` accepted for single-level continuation). `text`
    /// is the matched run verbatim so continuation preserves the author's
    /// marker style; `lastLevelStart` is the final `>`'s offset, used to peel
    /// one nesting level. Offsets are line-relative.
    internal static func quoteContinuationRun(
        in line: String
    ) -> (range: NSRange, text: String, lastLevelStart: Int, depth: Int)? {
        let nsLine = line as NSString
        func isHorizontalWhitespace(_ c: unichar) -> Bool { c == 0x20 || c == 0x09 }
        // At most three leading SPACES, matching the parser and the
        // renderer's `MarkdownBlockquote.markerRun`: a 4-space (or tab-led)
        // `>` line is indented code, and continuing a quote there inserted a
        // `> ` prefix the renderer showed as literal code text.
        var index = 0
        while index < nsLine.length, index < 3, nsLine.character(at: index) == 0x20 {
            index += 1
        }

        var depth = 0
        var end = 0
        var lastLevelStart = index
        while index < nsLine.length, nsLine.character(at: index) == 0x3E {
            lastLevelStart = index
            depth += 1
            index += 1
            if index < nsLine.length, isHorizontalWhitespace(nsLine.character(at: index)) {
                index += 1
            }
            end = index
        }

        guard depth > 0 else { return nil }
        let range = NSRange(location: 0, length: end)
        return (range, nsLine.substring(with: range), lastLevelStart, depth)
    }

    /// A list marker directly after the quote run. Task is checked before
    /// unordered because a task line also matches the unordered pattern.
    private static func quotedListContinuation(
        in remainder: String
    ) -> (markerLength: Int, nextPrefix: String)? {
        if let marker = MarkdownBlockMarkerParser.taskListMarker(in: remainder) {
            return (marker.range.length, marker.prefix)
        }
        if let marker = MarkdownBlockMarkerParser.unorderedListMarker(in: remainder) {
            return (marker.range.length, marker.prefix)
        }
        if let marker = MarkdownBlockMarkerParser.orderedListMarker(in: remainder) {
            return (marker.range.length, marker.nextPrefix)
        }
        return nil
    }
}
