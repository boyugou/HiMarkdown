import Foundation
import MarkdownCore

/// Source coordinates and delimiters for editing or copying part of an inline span.
package enum MarkdownInlineBoundaries {
    private static let inlineMarkers = CharacterSet(charactersIn: "*_~=<^`$[!:@")

    /// Check the live paragraph before asking the editor to resolve a stale
    /// parse. Soft-wrapped Markdown can open on one line and close on another.

    package static func mightContainFormatting(in source: NSString, at selection: NSRange) -> Bool {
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

    static func boundary(
        _ location: Int, in spans: [MarkdownSpan], source: NSString, exitsLiteral: Bool, reopensLiterals: Bool = false
    ) -> Int {
        var position = location
        for span in spans where NSLocationInRange(position, span.sourceRange) {
            if canReopen(span, in: source, reopensLiterals: reopensLiterals) {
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

    /// The next position with displayed text in the direction of a deletion, past the markup
    /// that begins at `location`. `enters` says into which spans it goes from outside.
    package static func pastMarkup(
        from location: Int, forward: Bool, in spans: [MarkdownSpan], source: NSString,
        enters: (MarkdownSpan) -> Bool = { _ in true }
    ) -> Int {
        var position = location
        func next(_ span: MarkdownSpan) -> Int? {
            let content = span.contentRange, whole = span.sourceRange
            guard content.length > 0 else { return nil }
            let start = forward ? whole.location : NSMaxRange(whole)
            let end = forward ? NSMaxRange(content) : content.location
            let entry = forward ? content.location : NSMaxRange(content)
            let exit = forward ? NSMaxRange(whole) : whole.location
            if position == start, position != entry {
                // Beside the caret a link shows its address, which can be edited word by word.
                if case .link = span.kind { return nil }
                return enters(span) && (canReopen(span, in: source)
                    || !MarkdownInlineStyle.styles(of: span.kind).isEmpty) ? entry : nil
            }
            return position == end && position != exit ? exit : nil
        }
        while true {
            var further: Int?
            for span in spans where further == nil { further = next(span) }
            guard let further else { return position }
            position = further
        }
    }

    /// A partial selection in an atomic span cannot be removed without
    /// changing its meaning. Leave the text intact and split after the span.

    static func envelopes(
        at position: Int, in spans: [MarkdownSpan], source: NSString, reopensLiterals: Bool = false
    ) -> [MarkdownSpan] {
        var result: [MarkdownSpan] = []
        for span in spans.reversed() where canReopen(span, in: source, reopensLiterals: reopensLiterals)
            && span.contentRange.location < position && position < NSMaxRange(span.contentRange) {
            if let outer = result.last,
               NSIntersectionRange(outer.contentRange, span.sourceRange) != span.sourceRange {
                continue
            }
            result.append(span)
        }
        return result
    }

    static func closer(for span: MarkdownSpan, in source: NSString) -> String {
        let original = source.substring(with: span.closingMarkupRange)
        if case .link = span.kind, original == "]" || original == "][]" {
            return "][" + source.substring(with: span.contentRange) + "]"
        }
        return original
    }

    /// Deletion can shorten an inline literal. Inserting a paragraph or
    /// arbitrary text into the same literal is a different operation.
    static func canReopen(_ span: MarkdownSpan, in source: NSString, reopensLiterals: Bool = false) -> Bool {
        guard span.openingMarkupRange.length > 0, span.closingMarkupRange.length > 0,
              NSMaxRange(span.concealedOpeningRange) == span.contentRange.location,
              span.closingMarkupRange.location == NSMaxRange(span.contentRange) else { return false }
        switch span.kind {
        case .link:
            // Angle autolinks and bracketed labels with nested brackets rely
            // on their complete source. A paragraph break exits them intact.
            return source.character(at: span.openingMarkupRange.location) == 0x5B
                && source.rangeOfCharacter(from: CharacterSet(charactersIn: "[]"), range: span.contentRange)
                .location == NSNotFound
        case .emphasis, .strong, .strongEmphasis, .strikethrough, .highlight,
             .htmlUnderline, .htmlInlineTag, .subscriptText, .superscriptText:
            return true
        case .code, .inlineMath, .wikilink:
            return reopensLiterals
        default:
            return false
        }
    }

    /// Match only envelopes on both sides of the break. For example, the
    /// caret in **Pl** and **an** belongs between the l and a. Different
    /// link destinations or different authored delimiters stay separate.
    static func joinedBoundary(
        _ gap: NSRange, between edges: [MarkdownSpan], in document: ParsedMarkdown,
        syntaxOptions: MarkdownSyntaxOptions
    ) -> NSRange {
        guard edges.count >= 2 else { return gap }
        let source = document.source as NSString
        var left = gap.location
        var right = NSMaxRange(gap)
        let outer = edges.reduce(gap) { NSUnionRange($0, $1.sourceRange) }
        let spans = withNestedSpans(edges, touching: outer, in: document, syntaxOptions: syntaxOptions)
        while let before = spans.first(where: { NSMaxRange($0.sourceRange) == left }),
              let after = spans.first(where: { $0.sourceRange.location == right }),
              before.kind == after.kind,
              canReopen(before, in: source), canReopen(after, in: source),
              source.substring(with: before.openingMarkupRange).isLiterallyEqual(
                  to: source.substring(with: after.openingMarkupRange)
              ),
              source.substring(with: before.closingMarkupRange).isLiterallyEqual(
                  to: source.substring(with: after.closingMarkupRange)
              ),
              closer(for: before, in: source) == source.substring(with: before.closingMarkupRange) {
            left = NSMaxRange(before.contentRange)
            right = after.contentRange.location
        }
        return NSRange(location: left, length: right - left)
    }

    static func isLiteral(_ span: MarkdownSpan) -> Bool {
        switch span.kind {
        case .code, .inlineMath, .image, .link, .wikilink, .ruby, .footnoteReference, .escape:
            return true
        default:
            return false
        }
    }

    package static func isSeparator(_ unit: UInt16) -> Bool {
        UnicodeScalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }

    static func trailingBackslashCount(before location: Int, in source: NSString) -> Int {
        var start = location
        while start > 0, source.character(at: start - 1) == 0x5C { start -= 1 }
        return location - start
    }

    static func withNestedSpans(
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
