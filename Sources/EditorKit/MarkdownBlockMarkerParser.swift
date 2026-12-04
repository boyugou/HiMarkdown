import Foundation
import MarkdownCore
import MarkdownRender

public enum MarkdownBlockMarkerParser {
    /// The first code unit after a quote, list, task, or heading prefix.
    static func inlineContentStart(in source: NSString, line: NSRange) -> Int {
        let quote = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
        let start = min(NSMaxRange(quote.range), NSMaxRange(line))
        let inner = source.substring(with: NSRange(location: start, length: NSMaxRange(line) - start))
        let prefix = taskListRemovalPrefixLength(in: inner)
            ?? unorderedListRemovalPrefixLength(in: inner)
            ?? orderedListRemovalPrefixLength(in: inner)
            ?? headingMarker(in: inner)?.range.length
            ?? 0
        return start + prefix
    }
    // The removal-prefix family accepts UNBOUNDED indent, matching the
    // parser's nesting. Child items are aligned with the parent's content
    // and can sit more than three spaces in. A 3-space cap made deep lines
    // unrecognizable to the toggles, flipping whole selections to ADD and
    // double-marking already-marked lines.
    public static func orderedListRemovalPrefixLength(in line: String) -> Int? {
        committedOrderedMarker(in: line as NSString)?.prefixRange.length
    }

    public static func unorderedListRemovalPrefixLength(in line: String) -> Int? {
        committedUnorderedMarker(in: line as NSString)?.prefixRange.length
    }

    public static func taskListRemovalPrefixLength(in line: String) -> Int? {
        let source = line as NSString
        let pattern = #"^[ \t]*[-+*][ \t]\[[ xX]\][ \t]"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        return match.range.length
    }

    public static func blockquoteRemovalPrefixLength(in line: String) -> Int? {
        let source = line as NSString
        let pattern = #"^[ \t]*>[ \t]?"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        return match.range.length
    }

    public static func unorderedListMarker(in line: String) -> (range: NSRange, prefix: String)? {
        let source = line as NSString
        guard let marker = committedUnorderedMarker(in: source) else { return nil }
        let prefix = source.substring(to: NSMaxRange(marker.prefixRange) - 1)
        return (marker.prefixRange, prefix + " ")
    }

    private static func committedUnorderedMarker(in source: NSString) -> MarkdownListMarkerGeometry? {
        let range = MarkdownBlockEditor.lineContentRange(in: source, lineRange: NSRange(location: 0, length: source.length))
        guard let marker = MarkdownListMarkerGeometry(in: source, line: range),
              marker.hasSeparatingWhitespace, marker.numberRange == nil else { return nil }
        return marker
    }

    public static func taskListMarker(in line: String) -> (range: NSRange, prefix: String)? {
        let source = line as NSString
        let pattern = #"^([ \t]*)([-+*])[ \t]\[[ xX]\][ \t]"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        let indentation = source.substring(with: match.range(at: 1))
        let marker = source.substring(with: match.range(at: 2))
        return (match.range, indentation + marker + " [ ] ")
    }

    public static func taskListCheckbox(in line: String) -> (
        checkboxRange: NSRange,
        stateRange: NSRange,
        isCompleted: Bool
    )? {
        let source = line as NSString
        // `|$` so an empty-body task (`- [ ]` at end of line/file) is toggleable,
        // matching the block parser and the render regex that draw its checkbox.
        let pattern = #"^[ \t]*[-+*][ \t](\[([ xX])\])(?=[ \t]|$)"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        let state = source.substring(with: match.range(at: 2))
        return (
            checkboxRange: match.range(at: 1),
            stateRange: match.range(at: 2),
            isCompleted: state == "x" || state == "X"
        )
    }

    public static func orderedListMarker(in line: String) -> (range: NSRange, nextPrefix: String)? {
        let source = line as NSString
        guard let marker = committedOrderedMarker(in: source), let numberRange = marker.numberRange,
              let number = Int(source.substring(with: numberRange)) else { return nil }
        let indentation = source.substring(to: marker.leadingLength)
        let separator = marker.delimiter == 0x29 ? ")" : "."
        let nextNumber = MarkdownListMarkerGeometry.orderedNumber(at: 1, startingAt: number)
        return (marker.prefixRange, "\(indentation)\(nextNumber)\(separator) ")
    }

    private static func committedOrderedMarker(in source: NSString) -> MarkdownListMarkerGeometry? {
        let range = NSRange(location: 0, length: source.length)
        guard let marker = MarkdownListMarkerGeometry(in: source, line: range),
              marker.hasSeparatingWhitespace, marker.numberRange != nil else { return nil }
        return marker
    }

    public static func headingMarker(in line: String) -> (range: NSRange, contentRange: NSRange)? {
        let source = line as NSString
        let pattern = #"^(#{1,6})[ \t]+"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        let contentStart = match.range.location + match.range.length
        var contentLength = source.length - contentStart
        // A CommonMark ATX closing sequence (a run of `#` at end of line, either
        // preceded by whitespace or forming the whole content, optionally with
        // trailing whitespace) is marker, not content: "## T ##" has content "T",
        // so toggling the heading off does not leave a stray "T ##".
        let content = source.substring(with: NSRange(location: contentStart, length: contentLength))
        if let closing = MarkdownRegexCache.regex(#"(?:^|[ \t])[ \t]*#+[ \t]*$"#)?
            .firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
            contentLength = closing.range.location
        }
        return (match.range, NSRange(location: contentStart, length: contentLength))
    }

    /// The ATX heading level (1-6) of `line`, or 0 when it is not a heading.
    /// Used to cycle a line's heading level from a single toolbar control.
    public static func headingLevel(in line: String) -> Int {
        guard let marker = headingMarker(in: line) else { return 0 }
        return (line as NSString).substring(with: marker.range).prefix { $0 == "#" }.count
    }

    public static func blockquoteMarker(in line: String) -> (range: NSRange, prefix: String)? {
        let source = line as NSString
        let pattern = #"^([ \t]*)>[ \t]?"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        let indentation = source.substring(with: match.range(at: 1))
        return (match.range, indentation + "> ")
    }

    public static func definitionDescriptionMarker(in line: String) -> (range: NSRange, prefix: String)? {
        let source = line as NSString
        let pattern = #"^([ \t]{0,3}):[ \t]"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else {
            return nil
        }

        let indentation = source.substring(with: match.range(at: 1))
        return (match.range, indentation + ": ")
    }

    /// Whether `line` is a fenced-code delimiter — a backtick or tilde run of
    /// three or more, optionally indented and carrying an info string. Mirrors
    /// what the parser accepts (both fence characters, any info string, except a
    /// backtick fence's info may not contain a backtick), so toggling a code
    /// block off unwraps every fence the parser styled as one — including
    /// `~~~` fences and info strings with non-word characters like `c++`.
    public static func isFenceLine(_ line: String) -> Bool {
        let source = line as NSString
        let pattern = #"^[ \t]*(`{3,}[^`]*|~{3,}.*)$"#
        guard let regex = MarkdownRegexCache.regex(pattern) else {
            return false
        }

        return regex.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) != nil
    }
}
