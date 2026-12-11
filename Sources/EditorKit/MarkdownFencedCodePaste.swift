import Foundation
import MarkdownCore

public enum MarkdownFencedCodePaste {
    /// A stale presentation needs a fresh parse only if the pasted source
    /// could contain a closing fence at one of the actual edit destinations.
    public static func couldCreateCloser(
        in source: NSString, replacementsInSourceOrder: [(range: NSRange, replacement: String)]
    ) -> Bool {
        longestCloser(in: source, after: replacementsInSourceOrder, for: nil) >= 3
    }

    /// Replacing text in a code body can make a line into a fence closer.
    /// Test the resulting source lines, including retained prefixes/suffixes,
    /// and lengthen only the delimiters necessary to keep the paste literal.
    public static func boundaryReplacements(
        in source: NSString,
        blocks: [MarkdownBlock],
        replacementsInSourceOrder: [(range: NSRange, replacement: String)]
    ) -> [(range: NSRange, replacement: String)] {
        var boundaries: [(range: NSRange, replacement: String)] = []
        for block in blocks {
            guard case .fencedCodeBlock = block.kind, let openingLine = block.markupRange else { continue }
            let bodyEnd = block.trailingMarkupRange == nil ? source.length : NSMaxRange(block.contentRange)
            let body = NSRange(location: block.contentRange.location, length: bodyEnd - block.contentRange.location)
            // A zero-line block has no editable line before the closing fence.
            guard NSMaxRange(openingLine) < body.location,
                  block.trailingMarkupRange?.location != body.location else { continue }
            let affectedBlock = NSRange(location: block.sourceRange.location,
                                        length: max(NSMaxRange(block.sourceRange), bodyEnd) - block.sourceRange.location)
            let touching = replacementsInSourceOrder.filter { edit in
                if edit.range.length == 0 {
                    return NSLocationInRange(edit.range.location, affectedBlock)
                        || (block.trailingMarkupRange == nil && edit.range.location == bodyEnd)
                }
                return NSIntersectionRange(edit.range, affectedBlock).length > 0
            }
            // A selection that reaches the fence syntax is a direct source
            // replacement. Do not compete with it by rewriting its markers.
            guard !touching.isEmpty, touching.allSatisfy({
                $0.range.location >= body.location && NSMaxRange($0.range) <= bodyEnd
            }) else { continue }

            let originalLine = source.substring(with: openingLine)
            guard let opener = MarkdownParser.fenceOpener(inLine: originalLine) else { continue }
            let collision = longestCloser(in: source, after: touching, for: opener)
            guard collision >= opener.count else { continue }

            let delimiter = String(repeating: String(opener.marker), count: collision + 1)
            boundaries.append((markerRange(in: openingLine, line: originalLine, marker: opener), delimiter))
            if let closingLine = block.trailingMarkupRange {
                let line = source.substring(with: closingLine)
                if let closer = MarkdownParser.fenceOpener(inLine: line), closer.count < delimiter.utf16.count {
                    boundaries.append((markerRange(in: closingLine, line: line, marker: closer), delimiter))
                }
            }
        }
        return boundaries
    }

    private static func markerRange(
        in range: NSRange, line: String, marker: (marker: Character, count: Int)
    ) -> NSRange {
        let indentation = line.prefix { $0 != marker.marker }.utf16.count
        return NSRange(location: range.location + indentation, length: marker.count)
    }

    private static func longestCloser(
        in source: NSString,
        after replacements: [(range: NSRange, replacement: String)],
        for opener: (marker: Character, count: Int)?
    ) -> Int {
        // Only lines touched by this paste can become a new closing fence.
        // Merge overlapping line ranges because multiple selections on one
        // line can create a closer together, even if neither would alone.
        var longest = 0
        var groupStart = replacements.startIndex
        var groupRange: NSRange?
        for index in replacements.indices {
            let range = replacements[index].range
            let lines = linesCoveringEdit(range, in: source)
            if let previous = groupRange, lines.location > NSMaxRange(previous) {
                longest = max(longest, longestCloser(in: previous, source: source,
                    replacements: replacements[groupStart..<index], opener: opener))
                groupStart = index
                groupRange = lines
            } else {
                groupRange = groupRange.map { NSUnionRange($0, lines) } ?? lines
            }
        }
        if let groupRange {
            longest = max(longest, longestCloser(in: groupRange, source: source,
                replacements: replacements[groupStart...], opener: opener))
        }
        return longest
    }

    private static func linesCoveringEdit(_ range: NSRange, in source: NSString) -> NSRange {
        // Match the parser's physical lines. NSString's lineRange also
        // splits on Unicode separators, which are ordinary body characters.
        var start = range.location
        if start > 0, start < source.length,
           source.character(at: start - 1) == 0x0D, source.character(at: start) == 0x0A {
            start -= 1
        }
        while start > 0, !isLineEnding(source.character(at: start - 1)) { start -= 1 }

        var end = NSMaxRange(range)
        while end < source.length, !isLineEnding(source.character(at: end)) { end += 1 }
        if end < source.length {
            let isCR = source.character(at: end) == 0x0D
            end += 1
            if isCR, end < source.length, source.character(at: end) == 0x0A { end += 1 }
        }
        return NSRange(location: start, length: end - start)
    }

    private static func isLineEnding(_ utf16Unit: unichar) -> Bool {
        utf16Unit == 0x0A || utf16Unit == 0x0D
    }

    private static func longestCloser(
        in range: NSRange,
        source: NSString,
        replacements: ArraySlice<(range: NSRange, replacement: String)>,
        opener: (marker: Character, count: Int)?
    ) -> Int {
        let edited = NSMutableString(string: source.substring(with: range))
        for edit in replacements.reversed() {
            edited.replaceCharacters(
                in: NSRange(location: edit.range.location - range.location, length: edit.range.length),
                with: edit.replacement
            )
        }
        return SourceLineIndex(edited as String).lines.reduce(0) { longest, candidate in
            let line = edited.substring(with: candidate.contentRange)
            guard let marker = MarkdownParser.fenceOpener(inLine: line),
                  MarkdownParser.isFenceCloser(line, forOpener: opener ?? marker) else { return longest }
            return max(longest, marker.count)
        }
    }
}
