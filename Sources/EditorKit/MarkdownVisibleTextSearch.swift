import Foundation
import MarkdownCore

/// Find and replace over the text a formatted document shows. Link addresses,
/// image sources and delimiters are part of the file but not of the page, so a
/// bulk replacement leaves them alone unless the person asks to include them.
public enum MarkdownVisibleTextSearch {
    public enum WordMatch: Sendable { case contains, startsWith, fullWord }

    public static func matches(
        of query: String,
        in document: ParsedMarkdown,
        nestedSpans: [MarkdownSpan] = [],
        options: NSString.CompareOptions = [.caseInsensitive],
        wordMatch: WordMatch = .contains,
        includesHiddenSource: Bool = false
    ) -> [NSRange] {
        let source = document.source as NSString
        guard !query.isEmpty, source.length > 0 else { return [] }
        let hidden = includesHiddenSource ? [] : hiddenRanges(in: document, nestedSpans: nestedSpans)
        let compare = options.subtracting([.backwards, .anchored])
        var results: [NSRange] = []
        var location = 0
        while location < source.length {
            let match = source.range(
                of: query, options: compare, range: NSRange(location: location, length: source.length - location)
            )
            guard match.location != NSNotFound, match.length > 0 else { break }
            // Part of an emoji or accented letter is not a match a person can see.
            let isWhole = source.rangeOfComposedCharacterSequences(for: match) == match
            if isWhole, !touches(hidden, match), matchesWord(match, in: source, rule: wordMatch) {
                results.append(match)
                location = NSMaxRange(match)
            } else {
                location = NSMaxRange(source.rangeOfComposedCharacterSequence(at: match.location))
            }
        }
        return results
    }

    /// Whether any part of `match` lies in `hidden`, as `hiddenRanges` returns it.
    public static func touches(_ hidden: [NSRange], _ match: NSRange) -> Bool {
        var low = 0
        var high = hidden.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(hidden[middle]) <= match.location { low = middle + 1 } else { high = middle }
        }
        return low < hidden.count && hidden[low].location < NSMaxRange(match)
    }

    /// Source with no visible counterpart, merged and in document order.
    public static func hiddenRanges(in document: ParsedMarkdown, nestedSpans: [MarkdownSpan]) -> [NSRange] {
        var ranges: [NSRange] = []
        for span in document.spans + nestedSpans {
            switch span.kind {
            // A formula is drawn. Its LaTeX commands are not words on the page.
            case .image, .inlineMath: ranges.append(span.sourceRange)
            default: ranges += [span.concealedOpeningRange, span.closingMarkupRange]
            }
        }
        for block in document.blocks {
            switch block.kind {
            case .mathBlock: ranges.append(block.sourceRange)
            case .fencedCodeBlock: ranges += [block.markupRange, block.trailingMarkupRange].compactMap { $0 }
            default: break
            }
        }
        var merged: [NSRange] = []
        for range in ranges.filter({ $0.location != NSNotFound && $0.length > 0 })
            .sorted(by: { $0.location < $1.location }) {
            if let last = merged.last, NSMaxRange(last) >= range.location {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    private static func matchesWord(_ match: NSRange, in source: NSString, rule: WordMatch) -> Bool {
        switch rule {
        case .contains: true
        case .startsWith: isWordBoundary(match.location, in: source)
        case .fullWord: isWordBoundary(match.location, in: source) && isWordBoundary(NSMaxRange(match), in: source)
        }
    }

    private static func isWordBoundary(_ location: Int, in source: NSString) -> Bool {
        guard location > 0, location < source.length else { return true }
        let before = source.substring(with: source.rangeOfComposedCharacterSequence(at: location - 1))
        let after = source.substring(with: source.rangeOfComposedCharacterSequence(at: location))
        return !(before.first.map(isWordCharacter) == true && after.first.map(isWordCharacter) == true)
    }

    private static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }
}
