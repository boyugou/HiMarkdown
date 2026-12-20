import Foundation
import MarkdownCore

/// Closes inline formatting before a paragraph break and reopens it around
/// the text on the other side. Source outside the break and its delimiters
/// stays byte-for-byte intact.
public enum MarkdownInlineParagraphSplit {
    public static func edit(
        in document: ParsedMarkdown, selection: NSRange, spans: [MarkdownSpan], syntaxOptions: MarkdownSyntaxOptions,
        paragraphSeparator: String? = nil
    ) -> MarkdownBlockEdit? {
        let text = document.source
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        let ordered = MarkdownInlineBoundaries.withNestedSpans(
            spans,
            touching: selection,
            in: document,
            syntaxOptions: syntaxOptions
        )
        .sorted { $0.sourceRange.length < $1.sourceRange.length }
        let cut = selectionOutsidePartiallySelectedLiteral(selection, spans: ordered, source: source)
        var start = MarkdownInlineBoundaries.boundary(
            cut.location,
            in: ordered,
            source: source,
            exitsLiteral: cut.length == 0
        )
        var end = MarkdownInlineBoundaries.boundary(
            NSMaxRange(cut),
            in: ordered,
            source: source,
            exitsLiteral: cut.length == 0
        )
        let left = MarkdownInlineBoundaries.envelopes(at: start, in: ordered, source: source)
        let right = MarkdownInlineBoundaries.envelopes(at: end, in: ordered, source: source)
        guard start != selection.location || end != NSMaxRange(selection) || !left.isEmpty || !right.isEmpty
        else { return nil }

        // Markdown emphasis cannot close after, or open before, a space.
        // Move the break across the word separator, including a soft newline
        // when a wrapped paragraph has an authored line break at the caret.
        if let inner = left.last {
            while start > inner.contentRange.location,
                  MarkdownInlineBoundaries.isSeparator(source.character(at: start - 1)) { start -= 1 }
            start = MarkdownInlineBoundaries.boundary(start, in: ordered, source: source, exitsLiteral: false)
        }
        if let inner = right.last {
            while end < NSMaxRange(inner.contentRange),
                  MarkdownInlineBoundaries.isSeparator(source.character(at: end)) { end += 1 }
            end = MarkdownInlineBoundaries.boundary(end, in: ordered, source: source, exitsLiteral: false)
        }
        guard start <= end,
              let plainBreak = MarkdownBlockEditor.paragraphBreakReturnEdit(
                  text: text, selectedRange: NSRange(location: start, length: end - start)
              ) else { return nil }

        let closing = MarkdownInlineBoundaries.envelopes(at: start, in: ordered, source: source).reversed()
            .map { MarkdownInlineBoundaries.closer(for: $0, in: source) }.joined()
        let openingSpans = MarkdownInlineBoundaries.envelopes(at: end, in: ordered, source: source)
        let opening = openingSpans.map { source.substring(with: $0.openingMarkupRange) }.joined()
        let escape = !closing.isEmpty && MarkdownInlineBoundaries.trailingBackslashCount(before: start, in: source)
            .isMultiple(of: 2) == false
            ? "\\"
            : ""
        let insertion = escape + closing + (paragraphSeparator ?? plainBreak.replacementString) + opening
        var replacement = insertion
        var editEnd = NSMaxRange(plainBreak.replacementRange)

        // Short and collapsed references originally use the entire label as
        // their key. After a split, both halves must explicitly keep that key.
        for span in openingSpans.reversed() {
            let suffix = MarkdownInlineBoundaries.closer(for: span, in: source)
            let original = source.substring(with: span.closingMarkupRange)
            guard suffix != original, span.closingMarkupRange.location >= editEnd else { continue }
            replacement += source.substring(with: NSRange(
                location: editEnd,
                length: span.closingMarkupRange.location - editEnd
            ))
            replacement += suffix
            editEnd = NSMaxRange(span.closingMarkupRange)
        }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: editEnd - start),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: start + insertion.utf16.count, length: 0)
        )
    }

    private static func selectionOutsidePartiallySelectedLiteral(
        _ selection: NSRange, spans: [MarkdownSpan], source: NSString
    ) -> NSRange {
        guard selection.length > 0 else { return selection }
        var end: Int?
        for span in spans where MarkdownInlineBoundaries.isLiteral(span) && !MarkdownInlineBoundaries.canReopen(
            span,
            in: source
        ) {
            let overlap = NSIntersectionRange(selection, span.sourceRange)
            guard overlap.length > 0, overlap != span.sourceRange else { continue }
            end = max(end ?? NSMaxRange(selection), NSMaxRange(span.sourceRange))
        }
        return end.map { NSRange(location: $0, length: 0) } ?? selection
    }
}
