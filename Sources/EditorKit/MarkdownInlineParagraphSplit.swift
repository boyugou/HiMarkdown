import Foundation
import MarkdownCore

/// Closes inline formatting before a paragraph break and reopens it around
/// the text on the other side. Source outside the break and its delimiters
/// stays byte-for-byte intact.
public enum MarkdownInlineParagraphSplit {
    private static let inlineMarkers = CharacterSet(charactersIn: "*_~=<^`$[!:@")

    /// Check the live paragraph before asking the editor to resolve a stale
    /// parse. Soft-wrapped Markdown can open on one line and close on another.
    public static func mightContainFormatting(in source: NSString, at selection: NSRange) -> Bool {
        let lines = source.lineRange(for: selection)
        if containsInlineMarkers(in: lines, source: source) { return true }
        var start = lines.location
        while start > 0 {
            let previous = source.lineRange(for: NSRange(location: start - 1, length: 0))
            guard hasText(in: previous, source: source) else { break }
            if containsInlineMarkers(in: previous, source: source) { return true }
            start = previous.location
        }
        var end = NSMaxRange(lines)
        while end < source.length {
            let following = source.lineRange(for: NSRange(location: end, length: 0))
            guard hasText(in: following, source: source) else { break }
            if containsInlineMarkers(in: following, source: source) { return true }
            end = NSMaxRange(following)
        }
        return false
    }

    public static func edit(
        in document: ParsedMarkdown, selection: NSRange, spans: [MarkdownSpan], syntaxOptions: MarkdownSyntaxOptions
    ) -> MarkdownBlockEdit? {
        let text = document.source
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        let ordered = withNestedSpans(spans, touching: selection, in: document, syntaxOptions: syntaxOptions)
            .sorted { $0.sourceRange.length < $1.sourceRange.length }
        let cut = selectionOutsidePartiallySelectedLiteral(selection, spans: ordered, source: source)
        var start = boundary(cut.location, in: ordered, source: source, exitsLiteral: cut.length == 0)
        var end = boundary(NSMaxRange(cut), in: ordered, source: source, exitsLiteral: cut.length == 0)
        let left = envelopes(at: start, in: ordered, source: source)
        let right = envelopes(at: end, in: ordered, source: source)
        guard start != selection.location || end != NSMaxRange(selection) || !left.isEmpty || !right.isEmpty else { return nil }

        // Markdown emphasis cannot close after, or open before, a space.
        // Move the break across the word separator, including a soft newline
        // when a wrapped paragraph has an authored line break at the caret.
        if let inner = left.last {
            while start > inner.contentRange.location, isSeparator(source.character(at: start - 1)) { start -= 1 }
            start = boundary(start, in: ordered, source: source, exitsLiteral: false)
        }
        if let inner = right.last {
            while end < NSMaxRange(inner.contentRange), isSeparator(source.character(at: end)) { end += 1 }
            end = boundary(end, in: ordered, source: source, exitsLiteral: false)
        }
        guard start <= end,
              let plainBreak = MarkdownBlockEditor.paragraphBreakReturnEdit(
                text: text, selectedRange: NSRange(location: start, length: end - start)
              ) else { return nil }

        let closing = envelopes(at: start, in: ordered, source: source).reversed()
            .map { closer(for: $0, in: source) }.joined()
        let openingSpans = envelopes(at: end, in: ordered, source: source)
        let opening = openingSpans.map { source.substring(with: $0.openingMarkupRange) }.joined()
        let escape = !closing.isEmpty && trailingBackslashCount(before: start, in: source).isMultiple(of: 2) == false ? "\\" : ""
        let insertion = escape + closing + plainBreak.replacementString + opening
        var replacement = insertion
        var editEnd = NSMaxRange(plainBreak.replacementRange)

        // Short and collapsed references originally use the entire label as
        // their key. After a split, both halves must explicitly keep that key.
        for span in openingSpans.reversed() {
            let suffix = closer(for: span, in: source)
            let original = source.substring(with: span.closingMarkupRange)
            guard suffix != original, span.closingMarkupRange.location >= editEnd else { continue }
            replacement += source.substring(with: NSRange(location: editEnd, length: span.closingMarkupRange.location - editEnd))
            replacement += suffix
            editEnd = NSMaxRange(span.closingMarkupRange)
        }
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: start, length: editEnd - start),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: start + insertion.utf16.count, length: 0)
        )
    }

    private static func boundary(_ location: Int, in spans: [MarkdownSpan], source: NSString, exitsLiteral: Bool) -> Int {
        var position = location
        for span in spans where NSLocationInRange(position, span.sourceRange) {
            if canReopen(span, in: source) {
                if position <= span.contentRange.location {
                    position = span.sourceRange.location
                } else if position >= NSMaxRange(span.contentRange) {
                    position = NSMaxRange(span.sourceRange)
                }
            } else if exitsLiteral, position > span.sourceRange.location, isLiteral(span) {
                position = NSMaxRange(span.sourceRange)
            }
        }
        return position
    }

    /// A partial selection in an atomic span cannot be removed without
    /// changing its meaning. Leave the text intact and split after the span.
    private static func selectionOutsidePartiallySelectedLiteral(
        _ selection: NSRange, spans: [MarkdownSpan], source: NSString
    ) -> NSRange {
        guard selection.length > 0 else { return selection }
        var end: Int?
        for span in spans where isLiteral(span) && !canReopen(span, in: source) {
            let overlap = NSIntersectionRange(selection, span.sourceRange)
            guard overlap.length > 0, overlap != span.sourceRange else { continue }
            end = max(end ?? NSMaxRange(selection), NSMaxRange(span.sourceRange))
        }
        return end.map { NSRange(location: $0, length: 0) } ?? selection
    }

    private static func envelopes(at position: Int, in spans: [MarkdownSpan], source: NSString) -> [MarkdownSpan] {
        var result: [MarkdownSpan] = []
        for span in spans.reversed() where canReopen(span, in: source)
            && span.contentRange.location < position && position < NSMaxRange(span.contentRange) {
            if let outer = result.last,
               NSIntersectionRange(outer.contentRange, span.sourceRange) != span.sourceRange {
                continue
            }
            result.append(span)
        }
        return result
    }

    private static func closer(for span: MarkdownSpan, in source: NSString) -> String {
        let original = source.substring(with: span.closingMarkupRange)
        if case .link = span.kind, original == "]" || original == "][]" {
            return "][" + source.substring(with: span.contentRange) + "]"
        }
        return original
    }

    private static func canReopen(_ span: MarkdownSpan, in source: NSString) -> Bool {
        guard span.openingMarkupRange.length > 0, span.closingMarkupRange.length > 0,
              NSMaxRange(span.openingMarkupRange) == span.contentRange.location,
              span.closingMarkupRange.location == NSMaxRange(span.contentRange) else { return false }
        switch span.kind {
        case .link:
            // Angle autolinks and bracketed labels with nested brackets rely
            // on their complete source. A paragraph break exits them intact.
            return source.character(at: span.openingMarkupRange.location) == 0x5B
                && source.rangeOfCharacter(from: CharacterSet(charactersIn: "[]"), range: span.contentRange).location == NSNotFound
        case .emphasis, .strong, .strongEmphasis, .strikethrough, .highlight,
             .htmlUnderline, .htmlInlineTag, .subscriptText, .superscriptText:
            return true
        default:
            return false
        }
    }

    private static func isLiteral(_ span: MarkdownSpan) -> Bool {
        switch span.kind {
        case .code, .inlineMath, .image, .link, .wikilink, .ruby, .footnoteReference, .escape:
            return true
        default:
            return false
        }
    }

    private static func isSeparator(_ unit: UInt16) -> Bool {
        UnicodeScalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }

    private static func trailingBackslashCount(before location: Int, in source: NSString) -> Int {
        var start = location
        while start > 0, source.character(at: start - 1) == 0x5C { start -= 1 }
        return location - start
    }

    private static func withNestedSpans(
        _ spans: [MarkdownSpan], touching selection: NSRange,
        in document: ParsedMarkdown, syntaxOptions: MarkdownSyntaxOptions
    ) -> [MarkdownSpan] {
        let source = document.source as NSString
        let parser = MarkdownParser(syntaxOptions: syntaxOptions)
        var result = spans
        var visited: Set<NSRange> = []
        var index = 0
        while index < result.count {
            let parent = result[index]
            index += 1
            let body = parent.contentRange
            guard canReopen(parent, in: source), body.length < parent.sourceRange.length,
                  body.location <= NSMaxRange(selection), NSMaxRange(body) >= selection.location,
                  visited.insert(body).inserted else { continue }
            guard containsInlineMarkers(in: body, source: source) else { continue }
            let text = source.substring(with: body)
            for span in parser.parseInlineSpans(text, resolvingReferencesIn: document) {
                func global(_ range: NSRange) -> NSRange {
                    NSRange(location: body.location + range.location, length: range.length)
                }
                let range = global(span.sourceRange)
                guard range.location <= NSMaxRange(selection), NSMaxRange(range) >= selection.location else { continue }
                let nested = MarkdownSpan(
                    kind: span.kind, sourceRange: range,
                    openingMarkupRange: global(span.openingMarkupRange), contentRange: global(span.contentRange),
                    closingMarkupRange: global(span.closingMarkupRange)
                )
                if !result.contains(nested) { result.append(nested) }
            }
        }
        return result
    }

    private static func hasText(in range: NSRange, source: NSString) -> Bool {
        source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: range).location != NSNotFound
    }

    private static func containsInlineMarkers(in range: NSRange, source: NSString) -> Bool {
        source.rangeOfCharacter(from: inlineMarkers, range: range).location != NSNotFound
            || source.range(of: "www.", options: .literal, range: range).location != NSNotFound
    }
}
