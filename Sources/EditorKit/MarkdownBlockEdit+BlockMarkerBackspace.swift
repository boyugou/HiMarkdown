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

        if let run = quoteContinuationRun(in: source.substring(with: lineRange)),
           selectedRange.location == lineRange.location + NSMaxRange(run.range) {
            if run.depth == 1 {
                return paragraphAfterRemovingMarker(in: source, lineRange: lineRange, markerLength: run.range.length)
            }
            let removal = NSRange(
                location: lineRange.location + run.lastLevelStart,
                length: NSMaxRange(run.range) - run.lastLevelStart
            )
            return MarkdownBlockEdit(
                replacementRange: removal,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: removal.location, length: 0)
            )
        }

        // A heading can stand in a quote and behind a list marker, whose own markers stay.
        var headingStart = NSMaxRange(MarkdownBlockquote.markerRun(atLineStart: lineRange.location, in: source).range)
        let text = NSRange(location: headingStart, length: max(0, NSMaxRange(lineRange) - headingStart))
        if let item = MarkdownListMarkerGeometry(in: source, line: text), item.hasSeparatingWhitespace {
            headingStart = NSMaxRange(item.prefixRange)
        }
        let heading = NSRange(location: headingStart, length: max(0, NSMaxRange(lineRange) - headingStart))
        if let markerLength = atxHeadingMarkerLength(in: source, lineRange: heading),
           selectedRange.location == headingStart + markerLength {
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: headingStart, length: markerLength),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: headingStart, length: 0)
            )
        }

        return nil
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
