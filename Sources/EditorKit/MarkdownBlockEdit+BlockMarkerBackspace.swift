import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// Backspace at the content start of a blockquote line or an ATX heading:
    /// removes the marker as a unit, mirroring `listMarkerBackspaceEdit`.
    /// Without this the press deletes the concealed space (`> quote` becomes
    /// `>quote`, still a quote — a visual no-op in rendered mode) or collapses
    /// the heading to a literal `#Head` paragraph. A nested quote outdents one
    /// `> ` level per press (mirroring the empty-quote Return ladder); an ATX
    /// heading drops its whole `#…# ` prefix. Returns nil when the caret is
    /// not at such a content start, so ordinary deletion applies elsewhere.
    static func quoteOrHeadingMarkerBackspaceEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        guard selectedRange.length == 0, selectedRange.location > 0 else { return nil }
        let source = text as NSString
        guard selectedRange.location <= source.length else { return nil }
        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))

        if let run = quoteMarkerRun(in: source, lineRange: lineRange),
           selectedRange.location == NSMaxRange(run.range) {
            let removal = NSRange(
                location: run.lastLevelStart,
                length: NSMaxRange(run.range) - run.lastLevelStart
            )
            return MarkdownBlockEdit(
                replacementRange: removal,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: removal.location, length: 0)
            )
        }

        if let markerLength = atxHeadingMarkerLength(in: source, lineRange: lineRange),
           selectedRange.location == lineRange.location + markerLength {
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: lineRange.location, length: markerLength),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: lineRange.location, length: 0)
            )
        }

        return nil
    }

    /// The CommonMark blockquote marker run: up to three leading spaces, then
    /// `>` markers each optionally followed by one space. `lastLevelStart` is
    /// the final `>`'s index, so a backspace can remove one nesting level.
    /// Scans the same form as `MarkdownBlockquote.markerRun` but also reports
    /// the last level's start, which that API does not expose.
    private static func quoteMarkerRun(
        in source: NSString,
        lineRange: NSRange
    ) -> (range: NSRange, lastLevelStart: Int)? {
        let limit = NSMaxRange(lineRange)
        var index = lineRange.location
        var leadingSpaces = 0
        while index < limit, leadingSpaces < 3, source.character(at: index) == 0x20 {
            index += 1
            leadingSpaces += 1
        }

        var depth = 0
        var end = lineRange.location
        var lastLevelStart = index
        while index < limit, source.character(at: index) == 0x3E {
            lastLevelStart = index
            depth += 1
            index += 1
            if index < limit, source.character(at: index) == 0x20 {
                index += 1
            }
            end = index
        }

        guard depth > 0 else { return nil }
        return (NSRange(location: lineRange.location, length: end - lineRange.location), lastLevelStart)
    }

    /// Length of an ATX heading prefix (`#{1,6}` plus its following
    /// whitespace, with up to three leading spaces) from the line start, or
    /// nil when the line is not an ATX heading (`#tag` has no space and is a
    /// hashtag, not a heading).
    private static func atxHeadingMarkerLength(in source: NSString, lineRange: NSRange) -> Int? {
        let limit = NSMaxRange(lineRange)
        var index = lineRange.location
        var leadingSpaces = 0
        while index < limit, leadingSpaces < 3, source.character(at: index) == 0x20 {
            index += 1
            leadingSpaces += 1
        }

        var hashes = 0
        while index < limit, source.character(at: index) == 0x23, hashes < 6 {
            index += 1
            hashes += 1
        }
        guard hashes > 0 else { return nil }

        var spaces = 0
        while index < limit, source.character(at: index) == 0x20 || source.character(at: index) == 0x09 {
            index += 1
            spaces += 1
        }
        guard spaces > 0 else { return nil }
        return index - lineRange.location
    }
}
