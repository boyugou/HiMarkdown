import Foundation

/// The source indentation and content column of a Markdown list marker.
/// The task checkbox belongs to the item's content, so it does not widen the
/// Markdown indentation needed for a child list.
public struct MarkdownListMarkerGeometry {
    static let maximumOrderedDigits = 9
    private static let maximumOrderedNumber = 999_999_999

    /// Lists can start at zero. After the highest representable marker,
    /// continue with one so subsequent items remain valid Markdown.
    public static func orderedNumber(at offset: Int, startingAt start: Int) -> Int {
        let remaining = maximumOrderedNumber - start
        if offset <= remaining { return start + offset }
        return 1 + (offset - remaining - 1) % maximumOrderedNumber
    }

    public let indent: Int
    public let leadingLength: Int
    public let contentColumn: Int
    public let numberRange: NSRange?
    public let delimiter: unichar
    /// Includes the marker and its first separating space, when present.
    public let prefixRange: NSRange
    public let hasSeparatingWhitespace: Bool
    /// Start of list content after valid marker padding.
    public let contentLocation: Int

    public init?(in source: NSString, line: NSRange) {
        let start = line.location
        let end = NSMaxRange(line)
        let leading = Self.leadingIndent(in: source, line: line)
        let marker = start + leading.length
        guard marker < end else { return nil }
        var cursor = marker
        while cursor < end, (0x30...0x39).contains(source.character(at: cursor)) {
            cursor += 1
        }
        let digits = cursor - marker
        guard cursor < end, digits <= Self.maximumOrderedDigits else { return nil }
        let delimiter = source.character(at: cursor)
        if digits > 0 {
            guard delimiter == 0x2E || delimiter == 0x29 else { return nil }
        } else {
            guard delimiter == 0x2D || delimiter == 0x2A || delimiter == 0x2B else { return nil }
        }
        cursor += 1
        guard cursor == end || Self.isHorizontalWhitespace(source.character(at: cursor)) else { return nil }
        let hasSeparatingWhitespace = cursor < end
        self.hasSeparatingWhitespace = hasSeparatingWhitespace
        self.prefixRange = NSRange(location: start, length: cursor - start + (hasSeparatingWhitespace ? 1 : 0))

        let markerEndColumn = leading.column + digits + 1
        var contentColumn = markerEndColumn
        while cursor < end, Self.isHorizontalWhitespace(source.character(at: cursor)) {
            contentColumn = Self.nextColumn(after: contentColumn, character: source.character(at: cursor))
            cursor += 1
        }
        // An empty item or a gap of five or more columns has one column of
        // marker padding. The rest of the gap belongs to the item body.
        if cursor == end || contentColumn - markerEndColumn > 4 {
            contentColumn = markerEndColumn + 1
            contentLocation = NSMaxRange(prefixRange)
        } else {
            contentLocation = cursor
        }

        if digits == 0 {
            var matchingMarkers = 1
            var probe = cursor
            while probe < end {
                let character = source.character(at: probe)
                if character == delimiter { matchingMarkers += 1 }
                else if !Self.isHorizontalWhitespace(character) { break }
                probe += 1
            }
            if probe == end, matchingMarkers >= 3 { return nil }
        }

        self.indent = leading.column
        self.leadingLength = leading.length
        self.contentColumn = max(markerEndColumn + 1, contentColumn)
        self.delimiter = delimiter
        self.numberRange = digits > 0 ? NSRange(location: marker, length: digits) : nil
    }

    public static func leadingIndent(in source: NSString, line: NSRange) -> (length: Int, column: Int) {
        var index = line.location
        var column = 0
        while index < NSMaxRange(line) {
            let character = source.character(at: index)
            guard isHorizontalWhitespace(character) else { break }
            column = nextColumn(after: column, character: character)
            index += 1
        }
        return (index - line.location, column)
    }

    /// How many of the spaces and tabs at the start of the line come before `column`.
    public static func leadingLength(in source: NSString, line: NSRange, column limit: Int) -> Int {
        var index = line.location
        var column = 0
        while column < limit, index < NSMaxRange(line), isHorizontalWhitespace(source.character(at: index)) {
            column = nextColumn(after: column, character: source.character(at: index))
            index += 1
        }
        return index - line.location
    }

    /// Looks through blank lines and deeper item bodies for the preceding
    /// item at the requested column or shallower. An intervening unindented
    /// block ends the search.
    ///
    /// With a `quoteDepth`, the lines are those of a quote: each counts from
    /// behind its markers, and a line of another depth ends the search.
    public static func precedingItem(
        in source: NSString, before start: Int, atOrAbove indent: Int, quoteDepth: Int = 0
    ) -> (location: Int, marker: Self)? {
        guard indent >= 0 else { return nil }
        var cursor = start
        var minimumBodyColumn = Int.max
        while cursor > 0 {
            var lineStart = 0
            var contentEnd = 0
            source.getLineStart(
                &lineStart,
                end: nil,
                contentsEnd: &contentEnd,
                for: NSRange(location: cursor - 1, length: 0)
            )
            var range = NSRange(location: lineStart, length: contentEnd - lineStart)
            if quoteDepth > 0 {
                let run = MarkdownBlockquote.markerRun(atLineStart: lineStart, in: source)
                guard run.depth == quoteDepth else { return nil }
                let content = min(NSMaxRange(run.range), contentEnd)
                range = NSRange(location: content, length: contentEnd - content)
            }
            if let marker = Self(in: source, line: range) {
                if marker.indent <= indent {
                    guard marker.contentColumn <= minimumBodyColumn else { return nil }
                    return (range.location, marker)
                }
            } else {
                let leading = leadingIndent(in: source, line: range)
                if leading.length < range.length {
                    guard leading.column > 0 else { return nil }
                    minimumBodyColumn = min(minimumBodyColumn, leading.column)
                }
            }
            cursor = lineStart
        }
        return nil
    }

    private static func isHorizontalWhitespace(_ character: unichar) -> Bool {
        character == 0x20 || character == 0x09
    }

    private static func nextColumn(after column: Int, character: unichar) -> Int {
        character == 0x09 ? column + 4 - column % 4 : column + 1
    }
}
