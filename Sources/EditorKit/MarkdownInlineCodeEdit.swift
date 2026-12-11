import Foundation
import MarkdownCore

public enum MarkdownInlineCodeEdit {
    public static func contains(_ range: NSRange, in body: NSRange) -> Bool {
        range.location >= body.location && NSMaxRange(range) <= NSMaxRange(body)
    }

    public static func touches(_ range: NSRange, span: MarkdownSpan) -> Bool {
        if range.length == 0 {
            return range.location > span.sourceRange.location && range.location < NSMaxRange(span.sourceRange)
        }
        return NSIntersectionRange(range, span.sourceRange).length > 0
    }

    public static func allowsProseFormatting(_ range: NSRange, across spans: [MarkdownSpan]) -> Bool {
        spans.allSatisfy { span in
            !touches(range, span: span)
                || (range != span.sourceRange && contains(span.sourceRange, in: range))
        }
    }

    /// Keep the selected code content intact when toggling its native style.
    public static func unwrap(_ span: MarkdownSpan, in source: NSString, selection: NSRange) -> MarkdownInlineEdit {
        let body = span.contentRange
        let start = min(max(selection.location, body.location), NSMaxRange(body))
        let end = min(max(NSMaxRange(selection), start), NSMaxRange(body))
        return MarkdownInlineEdit(
            replacementRange: span.sourceRange,
            replacementString: source.substring(with: body),
            selectedRangeAfterEdit: NSRange(location: span.sourceRange.location + start - body.location,
                                            length: end - start)
        )
    }

    public static func boundaryReplacements(
        in source: NSString,
        spans: [MarkdownSpan],
        replacements: [(range: NSRange, replacement: String)],
        syntaxOptions: MarkdownSyntaxOptions
    ) -> [(range: NSRange, replacement: String)] {
        spans.flatMap { span -> [(range: NSRange, replacement: String)] in
            let relevant = replacements.filter { touches($0.range, span: span) }
            guard !relevant.isEmpty, relevant.allSatisfy({ contains($0.range, in: span.contentRange) }) else { return [] }
            return boundaryReplacements(in: source, span: span, edits: relevant, allEdits: replacements,
                                        syntaxOptions: syntaxOptions)
        }
    }

    private static func boundaryReplacements(
        in source: NSString,
        span: MarkdownSpan,
        edits: [(range: NSRange, replacement: String)],
        allEdits: [(range: NSRange, replacement: String)],
        syntaxOptions: MarkdownSyntaxOptions
    ) -> [(range: NSRange, replacement: String)] {
        let closing = span.closingMarkupRange
        let opening = span.openingMarkupRange
        let previousOpening = source.substring(with: opening)
        let previousClosing = source.substring(with: closing)
        let previousLength = previousOpening.utf16.prefix { $0 == 0x60 }.count
        guard previousLength > 0 else { return [] }

        let content = span.contentRange
        let body = NSMutableString(string: source.substring(with: content))
        for edit in edits.reversed() {
            body.replaceCharacters(
                in: NSRange(location: edit.range.location - content.location, length: edit.range.length),
                with: edit.replacement
            )
        }
        let text = body as String
        if text.isEmpty { return [(opening, ""), (closing, "")] }

        let bodyRuns = backtickRuns(in: text)
        let needsWidening = bodyRuns.contains(previousLength)
        let delimiterLength: Int
        if needsWidening {
            // Avoid matching a stray backtick run elsewhere in the same
            // paragraph when replacing an existing pair with a longer one.
            let nearby = paragraphAfterReplacingSpan(in: source, span: span, with: " ", edits: allEdits).text
            let nearbyMax = backtickRuns(in: nearby).max() ?? 0
            let pastedMax = allEdits.lazy.flatMap { backtickRuns(in: $0.replacement) }.max() ?? 0
            let bodyMax = bodyRuns.max() ?? 0
            delimiterLength = max(nearbyMax, pastedMax, bodyMax) + 1
        } else {
            delimiterLength = previousLength
        }

        // The parser strips one outer space on each side when both are
        // present and the contents are not entirely spaces.
        let hasNonSpace = text.utf16.contains { $0 != 0x20 }
        let joinsMarker = text.utf16.first == 0x60 || text.utf16.last == 0x60
        let wouldLoseSpaces = text.utf16.first == 0x20 && text.utf16.last == 0x20
        let keepsPadding = previousOpening.utf16.count > previousLength
        let padded = hasNonSpace && (joinsMarker || wouldLoseSpaces || keepsPadding)
        let delimiter = String(repeating: "`", count: delimiterLength)
        let newOpening = padded ? delimiter + " " : delimiter
        let newClosing = padded ? " " + delimiter : delimiter
        var boundaries: [(range: NSRange, replacement: String)] = []
        if previousOpening != newOpening { boundaries.append((opening, newOpening)) }
        if previousClosing != newClosing { boundaries.append((closing, newClosing)) }
        if !boundaries.isEmpty, text.utf16.contains(where: { $0 == 0x0A || $0 == 0x0D }),
           !canRepresentMultilineBody(text, span: span, in: source, opening: newOpening, closing: newClosing,
                                      edits: allEdits, syntaxOptions: syntaxOptions) {
            return []
        }
        return boundaries
    }

    private static func canRepresentMultilineBody(
        _ body: String, span: MarkdownSpan, in source: NSString, opening: String, closing: String,
        edits: [(range: NSRange, replacement: String)], syntaxOptions: MarkdownSyntaxOptions
    ) -> Bool {
        // Verify a soft-wrap still parses as inline code. A blank line or a
        // widened line-leading delimiter can change the enclosing block.
        let preview = paragraphAfterReplacingSpan(in: source, span: span, with: opening + body + closing, edits: edits)
        let expected = NSRange(location: preview.spanStart + opening.utf16.count, length: body.utf16.count)
        return MarkdownParser(syntaxOptions: syntaxOptions).parse(preview.text).spans.contains {
            $0.kind == .code && $0.sourceRange.location == preview.spanStart && $0.contentRange == expected
        }
    }

    private static func paragraphAfterReplacingSpan(
        in source: NSString, span: MarkdownSpan, with replacement: String,
        edits: [(range: NSRange, replacement: String)]
    ) -> (text: String, spanStart: Int) {
        let nearby = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(
            in: source as String, at: span.sourceRange.location
        )
        let scope = NSUnionRange(nearby, span.sourceRange)
        let paragraph = NSMutableString(string: source.substring(with: scope))
        var start = span.sourceRange.location - scope.location
        let external = edits.filter { contains($0.range, in: scope) && !touches($0.range, span: span) }
        // Apply the whole paste window. A neighboring run can grow by
        // joining retained backticks and text pasted at another selection.
        let updates = (external + [(span.sourceRange, replacement)]).sorted {
            if $0.range.location == $1.range.location { return $0.range.length > $1.range.length }
            return $0.range.location > $1.range.location
        }
        for edit in updates {
            paragraph.replaceCharacters(in: NSRange(location: edit.range.location - scope.location,
                                                     length: edit.range.length), with: edit.replacement)
        }
        for edit in external where NSMaxRange(edit.range) <= span.sourceRange.location {
            start += edit.replacement.utf16.count - edit.range.length
        }
        return (paragraph as String, start)
    }

    private static func backtickRuns(in text: String) -> [Int] {
        var runs: [Int] = []
        var length = 0
        for unit in text.utf16 {
            if unit == 0x60 {
                length += 1
            } else if length > 0 {
                runs.append(length)
                length = 0
            }
        }
        if length > 0 { runs.append(length) }
        return runs
    }
}
