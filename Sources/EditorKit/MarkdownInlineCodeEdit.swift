import Foundation
import MarkdownCore

public enum MarkdownInlineCodeEdit {
    public typealias Replacement = (range: NSRange, replacement: String)

    public struct Plan {
        public var contents: [Replacement]
        public var boundaries: [Replacement] = []

        public init(contents: [Replacement]) {
            self.contents = contents
        }
    }

    public static func contains(_ range: NSRange, in body: NSRange) -> Bool {
        range.location >= body.location && NSMaxRange(range) <= NSMaxRange(body)
    }

    public static func touches(_ range: NSRange, span: MarkdownSpan) -> Bool {
        if range.length == 0 {
            return range.location > span.sourceRange.location && range.location < NSMaxRange(span.sourceRange)
        }
        return NSIntersectionRange(range, span.sourceRange).length > 0
    }

    /// Prose styles and links apply around code, never to part of it.
    public static func allowsProseFormatting(_ range: NSRange, across spans: [MarkdownSpan]) -> Bool {
        spans.allSatisfy { span in
            span.kind != .code || !touches(range, span: span)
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
            selectedRangeAfterEdit: NSRange(
                location: span.sourceRange.location + start - body.location,
                length: end - start
            )
        )
    }

    public static func plan(
        in source: NSString,
        spans: [MarkdownSpan],
        replacements: [Replacement],
        syntaxOptions: MarkdownSyntaxOptions
    ) -> Plan? {
        var plan = Plan(contents: replacements)
        for span in spans {
            let edits = plan.contents.indices.filter { touches(plan.contents[$0].range, span: span) }
            guard edits.allSatisfy({ contains(plan.contents[$0].range, in: span.contentRange) }),
                  !edits.isEmpty || plan.contents.contains(where: { reachesEdge($0.range, of: span) }) else { continue }
            var boundaries = boundaryReplacements(
                in: source,
                span: span,
                indices: edits,
                edits: plan.contents,
                syntaxOptions: syntaxOptions
            )
            if boundaries == nil {
                // An inline span cannot cross a paragraph break. Preserve
                // pasted text in the span using its inline whitespace form.
                for index in edits {
                    let text = plan.contents[index].replacement
                    plan.contents[index].replacement = String(text.map { $0.isNewline ? " " : $0 })
                }
                boundaries = boundaryReplacements(
                    in: source,
                    span: span,
                    indices: edits,
                    edits: plan.contents,
                    syntaxOptions: syntaxOptions
                )
            }
            guard let boundaries else { return nil }
            plan.boundaries.append(contentsOf: boundaries)
        }
        return plan
    }

    public static func reachesEdge(_ range: NSRange, of span: MarkdownSpan) -> Bool {
        NSMaxRange(range) == span.sourceRange.location || range.location == NSMaxRange(span.sourceRange)
    }

    public static func wrap(_ text: String, replacing selection: NSRange, in source: NSString) -> MarkdownInlineEdit? {
        let body = String(text.map { $0.isNewline ? " " : $0 })
        guard !body.isEmpty else { return nil }
        let paragraph = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(
            in: source as String,
            at: selection.location
        )
        let nearby = source.substring(with: NSUnionRange(paragraph, selection))
        let length = max(backtickRuns(in: nearby).max() ?? 0, backtickRuns(in: body).max() ?? 0) + 1
        let delimiter = String(repeating: "`", count: length)
        let pad = body.first == "`" || body.last == "`"
            || (body.first == " " && body.last == " " && body.contains { $0 != " " }) ? " " : ""
        let separatesOpening = selection.location > 0 && source.character(at: selection.location - 1) == 0x60
        let end = NSMaxRange(selection)
        let separatesClosing = end < source.length && source.character(at: end) == 0x60
        let opening = (separatesOpening ? " " : "") + delimiter + pad
        let closing = pad + delimiter + (separatesClosing ? " " : "")
        return MarkdownInlineEdit(
            replacementRange: selection,
            replacementString: opening + body + closing,
            selectedRangeAfterEdit: NSRange(
                location: selection.location + opening.utf16.count,
                length: body.utf16.count
            )
        )
    }

    private static func boundaryReplacements(
        in source: NSString,
        span: MarkdownSpan,
        indices: [Int],
        edits: [Replacement],
        syntaxOptions: MarkdownSyntaxOptions
    ) -> [Replacement]? {
        let closing = span.closingMarkupRange
        let opening = span.openingMarkupRange
        let previousOpening = source.substring(with: opening)
        let previousClosing = source.substring(with: closing)
        let previousLength = previousOpening.utf16.prefix { $0 == 0x60 }.count
        guard previousLength > 0 else { return [] }

        let content = span.contentRange
        let body = NSMutableString(string: source.substring(with: content))
        for index in indices.reversed() {
            let edit = edits[index]
            body.replaceCharacters(
                in: NSRange(location: edit.range.location - content.location, length: edit.range.length),
                with: edit.replacement
            )
        }
        let text = body as String
        if text.isEmpty { return [(opening, ""), (closing, "")] }

        let bodyRuns = backtickRuns(in: text)
        let needsWidening = bodyRuns.contains(previousLength)
        let changesEdge = edits.contains { reachesEdge($0.range, of: span) }
        let surrounding = needsWidening || changesEdge
            ? paragraphAfterReplacingSpan(in: source, span: span, with: " ", edits: edits)
            : nil
        let delimiterLength: Int
        if needsWidening, let surrounding {
            // Avoid matching a stray backtick run elsewhere in the same
            // paragraph when replacing an existing pair with a longer one.
            let nearbyMax = backtickRuns(in: surrounding.text).max() ?? 0
            let pastedMax = edits.lazy.flatMap { backtickRuns(in: $0.replacement) }.max() ?? 0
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
        let exterior = surrounding.map { $0.text as NSString }
        let start = surrounding?.spanStart ?? 0
        let separatesOpening = start > 0 && exterior?.character(at: start - 1) == 0x60
        let separatesClosing = start + 1 < (exterior?.length ?? 0) && exterior?.character(at: start + 1) == 0x60
        let newOpening = (separatesOpening ? " " : "") + delimiter + (padded ? " " : "")
        let newClosing = (padded ? " " : "") + delimiter + (separatesClosing ? " " : "")
        var boundaries: [Replacement] = []
        if previousOpening != newOpening { boundaries.append((opening, newOpening)) }
        if previousClosing != newClosing { boundaries.append((closing, newClosing)) }
        if !indices.isEmpty, text.contains(where: \.isNewline),
           !canRepresentMultilineBody(
               text,
               span: span,
               in: source,
               opening: newOpening,
               closing: newClosing,
               edits: edits,
               syntaxOptions: syntaxOptions
           ) {
            return nil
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
            $0.kind == .code && $0.contentRange == expected
        }
    }

    private static func paragraphAfterReplacingSpan(
        in source: NSString, span: MarkdownSpan, with replacement: String,
        edits: [(range: NSRange, replacement: String)]
    ) -> (text: String, spanStart: Int) {
        let nearby = MarkdownSelectionHelpers.paragraphRangeExcludingNewline(
            in: source as String, at: span.sourceRange.location
        )
        let scope = edits.lazy.filter { reachesEdge($0.range, of: span) }.reduce(NSUnionRange(
            nearby,
            span.sourceRange
        )) {
            NSUnionRange($0, $1.range)
        }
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
            paragraph.replaceCharacters(in: NSRange(
                location: edit.range.location - scope.location,
                length: edit.range.length
            ), with: edit.replacement)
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
