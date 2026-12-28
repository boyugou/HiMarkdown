import Foundation
import MarkdownCore

/// Deleting the line break between two lines joins their displayed text. The
/// second line loses its quote, list, or heading marker with the blank lines in
/// between, and the text stays in the block of the first line.
///
/// This is the inverse of Return, which starts a paragraph, item, or quote line
/// with one press. The source has more characters there: deleting only the
/// newline would write `- a- b`, or change nothing that is displayed.
///
/// Code, math, tables, and everything drawn as one object have rules of their
/// own (`MarkdownRenderedBlockDeletion`).
public enum MarkdownLineJoin {
    /// Forward deletion with the caret at the end of a line.
    /// - Parameter onlyAcrossMarkup: nil when the next line has no marker.
    public static func forwardDeletionEdit(
        blocks: @autoclosure () -> [MarkdownBlock], source: String, caretLocation: Int, onlyAcrossMarkup: Bool = false
    ) -> MarkdownBlockEdit? {
        let text = source as NSString
        guard let (upper, lower) = linesAroundBreak(at: caretLocation, in: text),
              !onlyAcrossMarkup || lower.hasMarkup else { return nil }
        return edit(joining: lower, to: upper, blocks: blocks(), in: text)
    }

    /// Whether the caret is at the end of the title of a callout, or of the text above one. The
    /// source of the title is `[!NOTE]`. Joined with other text, it would no longer be a callout.
    public static func protectsCalloutTitle(
        blocks: @autoclosure () -> [MarkdownBlock], source: String, caretLocation: Int
    ) -> Bool {
        guard let (upper, lower) = linesAroundBreak(at: caretLocation, in: source as NSString),
              upper.quoteDepth > 0 || lower.quoteDepth > 0 else { return false }
        return blocks().contains { block in
            guard case .alert = block.kind else { return false }
            return [upper.start, lower.start].contains(block.sourceRange.location)
        }
    }

    /// The line that ends at the caret and the next one that shows text.
    private static func linesAroundBreak(at caret: Int, in source: NSString) -> (upper: Line, lower: Line)? {
        guard caret > 0, caret < source.length else { return nil }
        let upper = Line(at: caret, in: source)
        guard upper.contentEnd == caret, !upper.isBlank else { return nil }
        var next = upper.end
        while next < source.length {
            let lower = Line(at: next, in: source)
            if !lower.isBlank, !lower.isEmptyQuote { return (upper, lower) }
            next = lower.end
        }
        return nil
    }

    /// Backspace with the caret at the start of a paragraph. A marker in front of
    /// the caret is removed first, by the rules for that marker.
    public static func backwardDeletionEdit(
        blocks: @autoclosure () -> [MarkdownBlock], source: String, caretLocation: Int
    ) -> MarkdownBlockEdit? {
        let text = source as NSString
        guard caretLocation > 0, caretLocation <= text.length else { return nil }
        let lower = Line(at: caretLocation, in: text)
        guard !lower.isBlank, !lower.hasMarkup, lower.textStart == caretLocation else { return nil }
        var upper: Line
        var previous = lower.start
        repeat {
            guard previous > 0 else { return nil }
            upper = Line(at: previous - 1, in: text)
            previous = upper.start
        } while upper.isBlank
        return edit(joining: lower, to: upper, blocks: blocks(), in: text)
    }

    /// The range to replace when a selection over several lines is deleted or typed over. Nil
    /// when that is the selection itself and no numbered item is involved.
    ///
    /// A selection that ends behind a line break leaves the marker of the next line. It would
    /// follow the text in front of the selection, as in `- - b`, so it is replaced as well. In
    /// front of a table or another block without text, the line break stays.
    public static func replacementRange(
        for selection: NSRange, blocks: @autoclosure () -> [MarkdownBlock], source: String
    ) -> NSRange? {
        let text = source as NSString
        let end = NSMaxRange(selection)
        guard selection.length > 0, end <= text.length,
              text.rangeOfCharacter(from: .newlines, range: selection).location != NSNotFound else { return nil }
        let upper = Line(at: selection.location, in: text)
        let lower = Line(at: end, in: text)
        let blocks = blocks()
        var range = selection
        if selection.location > upper.start, end == lower.start, end < text.length, !lower.isBlank,
           textBlock(of: upper, in: blocks) != nil || isNoteOrDefinition(upper, in: blocks) {
            let last = Line(at: end - 1, in: text)
            if textBlock(of: lower, in: blocks) == nil {
                range.length = max(0, last.contentEnd - selection.location)
            } else if lower.hasMarkup {
                range.length = lower.textStart - selection.location
            }
        }
        let lines = NSRange(location: upper.start, length: lower.end - upper.start)
        let hasNumbers = blocks.contains { block in
            switch block.kind {
            case .orderedListItem, .taskListItem(_, isOrdered: true):
                NSIntersectionRange(block.sourceRange, lines).length > 0
            default: false
            }
        }
        return range == selection && !hasNumbers ? nil : range
    }

    private struct Line {
        let start: Int
        let end: Int
        let contentEnd: Int
        let quoteDepth: Int
        /// Columns count from the end of the quote markers.
        let list: MarkdownListMarkerGeometry?
        let indent: Int
        /// The first displayed character.
        let textStart: Int
        let hasMarkup: Bool
        let isBlank: Bool

        init(at location: Int, in source: NSString) {
            let range = source.lineRange(for: NSRange(location: location, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: range)
            let limit = NSMaxRange(content)
            let quote = MarkdownBlockquote.markerRun(atLineStart: content.location, in: source)
            let quoteEnd = min(NSMaxRange(quote.range), limit)
            let inner = NSRange(location: quoteEnd, length: limit - quoteEnd)
            let markupEnd = MarkdownBlockMarkerParser.inlineContentStart(in: source, line: content)
            let marker = MarkdownListMarkerGeometry(in: source, line: inner)
            var text = max(markupEnd, marker?.contentLocation ?? markupEnd)
            while text < limit, [0x20, 0x09].contains(source.character(at: text)) { text += 1 }
            start = range.location
            end = NSMaxRange(range)
            contentEnd = limit
            quoteDepth = quote.depth
            list = marker
            indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: inner).column
            textStart = text
            hasMarkup = markupEnd > content.location || marker != nil
            isBlank = !hasMarkup && text == limit
        }

        var isEmptyQuote: Bool { quoteDepth > 0 && list == nil && textStart == contentEnd }
        /// The column of the text of the item this line belongs to.
        var bodyColumn: Int { list?.contentColumn ?? indent }
    }

    private static func edit(
        joining lower: Line, to upper: Line, blocks: [MarkdownBlock], in source: NSString
    ) -> MarkdownBlockEdit? {
        guard let upperBlock = textBlock(of: upper, in: blocks), upperBlock.setextUnderlineRange == nil,
              let lowerBlock = textBlock(of: lower, in: blocks) else { return nil }
        let gap = NSRange(location: upper.contentEnd, length: lower.textStart - upper.contentEnd)
        // The deletion of one line break stays with the text system, which
        // groups it with the deletions around it for Undo.
        guard gap.length > lower.start - upper.contentEnd || lower.start > upper.end else { return nil }

        // An empty `-` or `#` needs its space before text can follow.
        let isBareMarker = upperBlock.kind != .quote && upperBlock.contentRange.length == 0
            && ![0x20, 0x09].contains(source.character(at: upper.contentEnd - 1))
        let glue = isBareMarker && lower.textStart < lower.contentEnd ? " " : ""
        var edits = [MarkdownBlockEdit.SourceReplacement(range: gap, text: glue)]
        var next = lower.end
        if let underline = lowerBlock.setextUnderlineRange {
            let end = NSMaxRange(underline)
            edits.append(.init(range: NSRange(location: lower.contentEnd, length: end - lower.contentEnd), text: ""))
            next = NSMaxRange(source.lineRange(for: NSRange(location: end, length: 0)))
        }
        if let separator = separator(before: next, upper: upper, lower: lower, in: source) {
            edits.append(.init(range: NSRange(location: lower.contentEnd, length: 0), text: separator))
        }
        appendBodyEdits(of: lower, to: upper, in: source, edits: &edits)

        let caret = NSRange(location: upper.contentEnd, length: 0)
        guard let edit = MarkdownBlockEdit.replacing(edits, in: source, preserving: caret) else { return nil }
        return MarkdownBlockEdit(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedRangeAfterEdit: NSRange(location: caret.location + glue.utf16.count, length: 0)
        )
    }

    /// The block of a line of text. Nil for source text, drawn blocks, and the
    /// first line of a callout, whose text is a marker.
    private static func textBlock(of line: Line, in blocks: [MarkdownBlock]) -> MarkdownBlock? {
        var result: MarkdownBlock?
        for block in blocks where NSLocationInRange(line.start, block.sourceRange) && block.kind != .blank {
            guard !block.literalRanges.contains(where: { NSLocationInRange(line.start, $0)
                    || NSLocationInRange(max(line.start, line.contentEnd - 1), $0)
            }) else { return nil }
            switch block.kind {
            case .unorderedListItem where block.startsWithCode, .orderedListItem where block.startsWithCode:
                return nil
            case .paragraph, .heading, .quote, .unorderedListItem, .orderedListItem, .taskListItem:
                result = result ?? block
            case .alert where block.sourceRange.location < line.start:
                result = block
            default:
                return nil
            }
        }
        return result
    }

    /// Text like any other, but joining a line to it by its line break is left to the text view.
    private static func isNoteOrDefinition(_ line: Line, in blocks: [MarkdownBlock]) -> Bool {
        blocks.contains { block in
            switch block.kind {
            case .footnoteDefinition, .definitionTerm, .definitionDescription:
                NSLocationInRange(line.start, block.sourceRange)
            default: false
            }
        }
    }

    /// The next item or quote line had its own block above it. Without a blank
    /// line, `2. c` below a paragraph would become a part of that paragraph.
    private static func separator(before next: Int, upper: Line, lower: Line, in source: NSString) -> String? {
        guard next < source.length, lower.hasMarkup, upper.list == nil, upper.indent == 0 else { return nil }
        let following = Line(at: next, in: source)
        let staysInQuote = upper.quoteDepth > 0 && following.quoteDepth > 0
        guard following.hasMarkup, following.list != nil || following.quoteDepth > 0, !staysInQuote,
              lower.start > upper.end || following.list?.numberRange != nil else { return nil }
        return source.substring(with: NSRange(location: lower.contentEnd, length: lower.end - lower.contentEnd))
    }

    /// What is inside the second item moves with its text into the first.
    private static func appendBodyEdits(
        of lower: Line, to upper: Line, in source: NSString, edits: inout [MarkdownBlockEdit.SourceReplacement]
    ) {
        guard let list = lower.list, upper.quoteDepth == 0, lower.quoteDepth == 0,
              let body = MarkdownListIndentation.bodyRange(in: source, itemAt: lower.start) else { return }
        let shift = upper.bodyColumn - list.contentColumn
        guard shift != 0 else { return }
        var location = body.location
        while location < NSMaxRange(body) {
            let line = Line(at: location, in: source)
            if !line.isBlank {
                let indent = MarkdownListMarkerGeometry.leadingIndent(
                    in: source, line: NSRange(location: line.start, length: line.contentEnd - line.start)
                )
                edits.append(.init(
                    range: NSRange(location: line.start, length: indent.length),
                    text: String(repeating: " ", count: max(0, indent.column + shift))
                ))
            }
            location = line.end
        }
    }
}

private extension MarkdownBlock {
    /// Whether a code fence stands behind the marker of this list item. The item has no text then.
    var startsWithCode: Bool {
        contentRange.length == 0 && NSMaxRange(contentRange) < NSMaxRange(sourceRange)
    }
}
