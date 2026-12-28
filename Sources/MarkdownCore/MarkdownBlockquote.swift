import Foundation

/// Shared analysis of a blockquote line's leading `>` markers, used by both the
/// renderer (to conceal the markers and indent by depth) and the text view (to
/// draw one accent bar per nesting level). Keeping the scan in one place means
/// the indentation and the bars always agree on depth.
public enum MarkdownBlockquote {
    public struct MarkerRun {
        public let depth: Int
        public let range: NSRange
        public let lastMarkerLocation: Int

        package func isEmpty(on block: MarkdownBlock) -> Bool {
            depth > 0 && NSMaxRange(range) == NSMaxRange(block.sourceRange)
        }
    }

    /// The nesting depth and the source range of the full leading marker run
    /// for the blockquote line beginning at `lineStart`.
    ///
    /// Recognizes the CommonMark form: up to three leading spaces, then a run of
    /// `>` markers each optionally followed by a space or tab (`>`, `> > `,
    /// `>>`, …). `depth` is the count of `>`; `range` spans from `lineStart`
    /// through the space after the last marker, i.e. everything that should be
    /// concealed. Returns depth 0 with an empty range when the line is not a
    /// blockquote.
    public static func markerRun(atLineStart lineStart: Int, in source: NSString) -> MarkerRun {
        let length = source.length
        guard lineStart >= 0, lineStart < length else {
            return MarkerRun(depth: 0, range: NSRange(location: lineStart, length: 0), lastMarkerLocation: lineStart)
        }

        var index = lineStart
        // Up to three leading spaces are still part of the same blockquote.
        var leadingSpaces = 0
        while index < length, leadingSpaces < 3, source.character(at: index) == 0x20 {
            index += 1
            leadingSpaces += 1
        }

        var depth = 0
        var end = lineStart
        var lastMarkerLocation = lineStart
        while index < length, source.character(at: index) == 0x3E /* > */ {
            depth += 1
            lastMarkerLocation = index
            index += 1
            if index < length {
                let separator = source.character(at: index)
                if separator == 0x20 || separator == 0x09 { index += 1 }
            }
            end = index
        }

        return MarkerRun(
            depth: depth,
            range: NSRange(location: lineStart, length: end - lineStart),
            lastMarkerLocation: lastMarkerLocation
        )
    }
}

public extension MarkdownBlock {
    /// Whether text on the line below this line of a quote goes on with the quote, although it has
    /// no `>`. Only text goes on like that: an empty line, a heading, a rule, a table, and code end there.
    func quotedTextGoesOnBelow(in source: NSString) -> Bool {
        let markers = MarkdownBlockquote.markerRun(atLineStart: sourceRange.location, in: source)
        let start = NSMaxRange(markers.range)
        guard kind == .quote, quotedCodeRanges.isEmpty, start < NSMaxRange(sourceRange) else { return false }
        let line = source.substring(with: NSRange(location: start, length: NSMaxRange(sourceRange) - start))
        guard let first = line.first(where: { !$0.isWhitespace }) else { return false }
        switch first {
        case "|": return false
        case "#": return MarkdownParser().parseATXHeadingLine(line) == nil
        case "-", "*", "_": return !MarkdownParser().isThematicBreakLine(line)
        case "`", "~": return MarkdownParser.fenceOpener(inLine: line) == nil
        default: return true
        }
    }
}

public extension [MarkdownBlock] {
    /// The index behind the quote that starts at `index`, with the lines that go on with its text.
    func endOfQuote(from index: Int, in source: NSString) -> Int {
        var end = index + 1
        while end < count, self[end].kind == .quote
            || self[end].kind == .paragraph && self[end].continuesText(of: self[end - 1], in: source) { end += 1 }
        return end
    }
}
