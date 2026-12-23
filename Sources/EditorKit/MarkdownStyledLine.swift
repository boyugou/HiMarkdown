import Foundation
import MarkdownCore
import MarkdownRender

/// A source line, taken apart into its text and the markers in front of it.
struct MarkdownStyledLine {
    /// With the line ending.
    let range: NSRange
    let quote: NSRange
    let quoteDepth: Int
    /// Behind the quote markers, without the line ending.
    let content: NSRange
    let indent: (length: Int, column: Int)
    let list: MarkdownListMarkerGeometry?
    let task: MarkdownTaskListMarker?
    /// The `#` run with the space behind it, and the text without a closing run.
    let heading: (marker: NSRange, text: NSRange)?
    let headingLevel: Int
    let isThematicBreak: Bool
    /// The row of a table, the title of a callout, and a definition are no text. A type would
    /// break them.
    let isText: Bool

    init(in source: NSString, at location: Int) {
        range = source.lineRange(for: NSRange(location: location, length: 0))
        let line = MarkdownBlockEditor.lineContentRange(in: source, lineRange: range)
        let run = MarkdownBlockquote.markerRun(atLineStart: range.location, in: source)
        quoteDepth = run.depth
        let start = run.depth > 0 ? min(NSMaxRange(run.range), NSMaxRange(line)) : range.location
        quote = NSRange(location: range.location, length: start - range.location)
        content = NSRange(location: start, length: NSMaxRange(line) - start)
        indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content)
        list = MarkdownListMarkerGeometry(in: source, line: content)
        task = MarkdownTaskListMarker(in: source, line: content)

        let textStart = task?.contentRange.location ?? list?.contentLocation ?? start + indent.length
        let text = source.substring(with: NSRange(location: textStart, length: NSMaxRange(content) - textStart))
        let marker = MarkdownBlockMarkerParser.headingMarker(in: text)
        heading = marker.map {
            (
                NSRange(location: textStart, length: $0.range.length),
                NSRange(location: textStart + $0.contentRange.location, length: $0.contentRange.length)
            )
        }
        headingLevel = marker == nil ? 0 : MarkdownBlockMarkerParser.headingLevel(in: text)
        let marks = text.filter { !$0.isWhitespace }
        isThematicBreak = list == nil && marks.count >= 3
            && ["-", "*", "_"].contains { mark in marks.allSatisfy { String($0) == mark } }
        let isMarkup = list == nil && (text.hasPrefix("|") || text.hasPrefix(": ")
            || text.range(of: #"^\[[^\]]+\]:"#, options: .regularExpression) != nil
            || run.depth > 0 && text.hasPrefix("[!"))
        isText = content.length > indent.length && !isThematicBreak && !isMarkup
    }

    var isBlank: Bool { content.length == indent.length }
    /// Blank and outside of a quote, so that a new block can start there.
    var isEmptyParagraph: Bool { isBlank && quoteDepth == 0 }
    /// Without a marker of its own, so that a line above can take it in.
    var isPlainText: Bool { isText && list == nil && heading == nil }
    /// The first character behind a list marker and its checkbox.
    var textStart: Int { task?.contentRange.location ?? list?.contentLocation ?? content.location + indent.length }

    func next(in source: NSString) -> Self? {
        NSMaxRange(range) < source.length ? Self(in: source, at: NSMaxRange(range)) : nil
    }

    func previous(in source: NSString) -> Self? {
        range.location > 0 ? Self(in: source, at: range.location - 1) : nil
    }

    /// The `===` or `---` below that makes this line a heading.
    func underline(in source: NSString) -> Self? {
        guard isPlainText, let next = next(in: source), next.quoteDepth == quoteDepth else { return nil }
        let marks = source.substring(with: next.content).trimmingCharacters(in: .whitespaces)
        return !marks.isEmpty && (marks.allSatisfy { $0 == "=" } || marks.allSatisfy { $0 == "-" }) ? next : nil
    }

    /// The nearest item of the same list, above or below.
    func sibling(in source: NSString, above: Bool) -> MarkdownListMarkerGeometry? {
        var line = above ? previous(in: source) : next(in: source)
        while let candidate = line, candidate.isBlank || candidate.quoteDepth == quoteDepth {
            if !candidate.isBlank, candidate.indent.column <= indent.column {
                return candidate.indent.column == indent.column ? candidate.list : nil
            }
            line = above ? candidate.previous(in: source) : candidate.next(in: source)
        }
        return nil
    }

    /// Whether the line belongs to a list item above it.
    func isInsideItem(in source: NSString) -> Bool {
        guard indent.column > 0 else { return false }
        var line = previous(in: source)
        while let candidate = line, candidate.isBlank || candidate.quoteDepth == quoteDepth {
            if let list = candidate.list, list.contentColumn <= indent.column { return true }
            if !candidate.isBlank, candidate.indent.column == 0 { return false }
            line = candidate.previous(in: source)
        }
        return false
    }

    /// Goes in front of this line when it becomes plain text. Below a list item, a quote, or a
    /// paragraph it would be a part of them without a blank line.
    func separatorAbove(in source: NSString) -> String {
        guard let above = previous(in: source), !above.isBlank, above.heading == nil, !above.isThematicBreak
        else { return "" }
        return separator(from: above, in: source)
    }

    /// A line break in front of this line. In a quote it repeats the quote markers.
    func separator(from above: Self, in source: NSString) -> String {
        let newline = MarkdownBlockEditor.inferredNewline(
            in: source, lineRange: above.range, insertionLocation: range.location
        )
        guard quoteDepth > 0, above.quoteDepth > 0 else { return newline }
        return source.substring(with: quote).trimmingCharacters(in: .whitespaces) + newline
    }
}
