import Foundation
import MarkdownCore

/// A visual selection is made in displayed text, though its endpoints are
/// stored as source offsets. Repair only the markup those endpoints bisect.
public struct MarkdownFormattedSelection {
    public enum Replacement {
        case edit(MarkdownBlockEdit)
        /// Show the whole indivisible item before allowing a destructive edit.
        case select(NSRange)
    }

    public enum Fragment {
        case markdown(String)
        case plainText
    }

    private typealias Boundaries = MarkdownInlineBoundaries
    private let document: ParsedMarkdown
    private let source: NSString
    private let selection: NSRange
    private let spans: [MarkdownSpan]

    public init?(
        document: ParsedMarkdown, selection: NSRange, spans: [MarkdownSpan], syntaxOptions: MarkdownSyntaxOptions
    ) {
        let source = document.source as NSString
        guard selection.length > 0, MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        self.document = document
        self.source = source
        self.selection = selection
        self.spans = Boundaries.withNestedSpans(spans, touching: selection, in: document, syntaxOptions: syntaxOptions)
            .sorted { $0.sourceRange.length < $1.sourceRange.length }
    }

    public func clipboardFragment() -> Fragment? {
        guard !isExplicitMarkupSelection else { return nil }
        if spans.contains(where: { isPartiallySelectedLiteral($0) }) { return .plainText }
        let start = Boundaries.boundary(selection.location, in: spans, source: source, exitsLiteral: false)
        let end = Boundaries.boundary(NSMaxRange(selection), in: spans, source: source, exitsLiteral: false)
        let opening = Boundaries.envelopes(at: start, in: spans, source: source)
        let closing = Boundaries.envelopes(at: end, in: spans, source: source)
        guard start <= end else { return nil }
        let includedDefinitions = definitionsCopied(from: start, until: end)
        let changesBoundaries = start != selection.location || end != NSMaxRange(selection)
            || !opening.isEmpty || !closing.isEmpty
        let rewritesReferences = spans.contains { span in
            isReferenceLink(span) && span.sourceRange.location >= start && NSMaxRange(span.sourceRange) <= end
                && clipboardCloser(for: span, keeping: includedDefinitions) != source
                .substring(with: span.closingMarkupRange)
        }
        guard changesBoundaries || rewritesReferences else { return nil }

        let left = trimBoundary(at: start, envelopes: opening, fromLeft: true, limit: end, crossedSpans: spans)
        let right = trimBoundary(
            at: end,
            envelopes: closing,
            fromLeft: false,
            limit: left.location,
            crossedSpans: spans
        )
        guard left.location < right.location else { return .plainText }

        let leading = open(left.envelopes)
        let trailing = right.envelopes.reversed().map { clipboardCloser(for: $0, keeping: includedDefinitions) }
            .joined()
        let body = clipboardBody(from: left.location, to: right.location, keeping: includedDefinitions)
        return .markdown(
            left
                .spaces + leading + body + escapeBeforeCloser(trailing, at: right.location) + trailing + right.spaces
        )
    }

    public func replacing(with text: String) -> Replacement? {
        guard !isExplicitMarkupSelection else { return nil }
        var expanded = selection
        for span in spans where isPartiallySelectedLiteral(span)
            &&
            (NSIntersectionRange(span.contentRange, selection) != selection || text.isEmpty && span
                .contentRange == selection) {
            expanded = NSUnionRange(expanded, span.sourceRange)
        }
        if expanded != selection { return .select(expanded) }

        // If both sides are still inside the same parent span, its source
        // delimiters already surround the inserted text.
        let breaksParagraph = text.contains(where: \.isNewline)
        let crossed = spans.filter { span in
            let contains = NSIntersectionRange(span.contentRange, selection) == selection
            return !contains || breaksParagraph || (text.isEmpty && selection == span.contentRange)
        }
        let start = Boundaries.boundary(selection.location, in: crossed, source: source, exitsLiteral: false)
        let end = Boundaries.boundary(NSMaxRange(selection), in: crossed, source: source, exitsLiteral: false)
        let closing = Boundaries.envelopes(at: start, in: crossed, source: source)
        let opening = Boundaries.envelopes(at: end, in: crossed, source: source)
        guard start <= end, start != selection.location || end != NSMaxRange(selection)
            || !closing.isEmpty || !opening.isEmpty else { return nil }

        var left = trimBoundary(at: start, envelopes: closing, fromLeft: false, limit: 0, crossedSpans: crossed)
        var right = trimBoundary(
            at: end,
            envelopes: opening,
            fromLeft: true,
            limit: source.length,
            crossedSpans: crossed
        )
        // A letter touching a complete `_word_` turns its underscores into
        // literal text. Include that neighbor so its marker can change too.
        let joined = left.spaces + text + right.spaces
        if left.envelopes.isEmpty, let next = joined.unicodeScalars.first,
           let neighbor = spans.first(where: { underscored($0) && NSMaxRange($0.sourceRange) == left.location }),
           !MarkdownParser.emphasisFlanking(
               marker: 0x5F, before: scalarBefore(neighbor.closingMarkupRange.location), after: next
           ).closes {
            left = (neighbor.closingMarkupRange.location, left.spaces, [neighbor])
        }
        if right.envelopes.isEmpty, let previous = joined.unicodeScalars.last,
           let neighbor = spans.first(where: { underscored($0) && $0.sourceRange.location == right.location }),
           !MarkdownParser.emphasisFlanking(
               marker: 0x5F, before: previous, after: scalarAt(neighbor.contentRange.location)
           ).opens {
            right = (neighbor.contentRange.location, right.spaces, [neighbor])
        }
        var leftEnvelopes = left.envelopes
        var rightEnvelopes = right.envelopes

        // Equal formatting can span the join. Emitting four adjacent stars
        // between the two surviving bold words would leave stray markup.
        if !breaksParagraph, left.spaces.isEmpty, right.spaces.isEmpty {
            while let before = leftEnvelopes.first, let after = rightEnvelopes.first,
                  before.kind == after.kind, open([before]) == open([after]),
                  Boundaries.closer(for: before, in: source) == Boundaries.closer(for: after, in: source) {
                leftEnvelopes.removeFirst()
                rightEnvelopes.removeFirst()
            }
        }
        var trailing = leftEnvelopes.reversed().map { Boundaries.closer(for: $0, in: source) }.joined()
        var opener = open(rightEnvelopes)
        let middle = left.spaces + text + right.spaces
        var editStart = left.location
        var retainedLeft = ""
        var changedCloser: (range: NSRange, value: String)?
        if let outer = leftEnvelopes.first, let mark = emphasisMarker(in: open([outer])) {
            let length = outer.closingMarkupRange.length
            let before = trailing.dropLast(length).unicodeScalars.last ?? scalarBefore(left.location)
            let after = (middle + opener).unicodeScalars.first ?? scalarAt(right.location)
            if !MarkdownParser.emphasisFlanking(marker: mark, before: before, after: after).closes {
                guard mark == 0x5F,
                      MarkdownParser.emphasisFlanking(marker: 0x2A, before: before, after: after).closes else {
                    return .select(NSUnionRange(selection, outer.sourceRange))
                }
                editStart = outer.openingMarkupRange.location
                let remaining = NSRange(
                    location: NSMaxRange(outer.openingMarkupRange),
                    length: left.location - NSMaxRange(outer.openingMarkupRange)
                )
                let stars = String(repeating: "*", count: length)
                retainedLeft = stars + source.substring(with: remaining)
                trailing = trailing.dropLast(length) + stars
            }
        }
        if let outer = rightEnvelopes.first, let mark = emphasisMarker(in: open([outer])) {
            let length = outer.openingMarkupRange.length
            let before = (trailing + middle).unicodeScalars.last ?? scalarBefore(left.location)
            let after = opener.dropFirst(length).unicodeScalars.first ?? scalarAt(right.location)
            let collides = middle.isEmpty && trailing.last == opener.first
            if collides || !MarkdownParser.emphasisFlanking(marker: mark, before: before, after: after).opens {
                let alternative: UInt16 = mark == 0x2A ? 0x5F : 0x2A
                guard MarkdownParser.emphasisFlanking(marker: alternative, before: before, after: after).opens else {
                    return .select(NSUnionRange(selection, outer.sourceRange))
                }
                let delimiter = String(repeating: alternative == 0x2A ? "*" : "_", count: length)
                opener = delimiter + opener.dropFirst(length)
                changedCloser = (outer.closingMarkupRange, delimiter)
            }
        }

        var beforeCaret = retainedLeft + escapeBeforeCloser(trailing, at: left.location) + trailing + left.spaces + text
        let beforeOpener = (beforeCaret + right.spaces) as NSString
        var slashes = Boundaries.trailingBackslashCount(before: beforeOpener.length, in: beforeOpener)
        if slashes == beforeOpener.length {
            slashes += Boundaries.trailingBackslashCount(before: editStart, in: source)
        }
        let needsEscape = !opener.isEmpty && !slashes.isMultiple(of: 2)
        if needsEscape && right.spaces.isEmpty { beforeCaret += "\\" }
        var replacement = beforeCaret + right.spaces + opener
        var editEnd = right.location
        for span in right.envelopes.reversed() {
            let alternative = changedCloser.flatMap { $0.range == span.closingMarkupRange ? $0.value : nil }
            let suffix = alternative ?? Boundaries.closer(for: span, in: source)
            let raw = source.substring(with: span.closingMarkupRange)
            guard suffix != raw, span.closingMarkupRange.location >= editEnd else { continue }
            replacement += source.substring(with: NSRange(
                location: editEnd,
                length: span.closingMarkupRange.location - editEnd
            ))
            replacement += suffix
            editEnd = NSMaxRange(span.closingMarkupRange)
        }
        return .edit(MarkdownBlockEdit(
            replacementRange: NSRange(location: editStart, length: editEnd - editStart),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: editStart + beforeCaret.utf16.count, length: 0)
        ))
    }

    private func isPartiallySelectedLiteral(_ span: MarkdownSpan) -> Bool {
        guard Boundaries.isLiteral(span), !Boundaries.canReopen(span, in: source) else { return false }
        let intersection = NSIntersectionRange(selection, span.sourceRange)
        return intersection.length > 0 && intersection != span.sourceRange
    }

    private var isExplicitMarkupSelection: Bool {
        spans.contains { span in
            NSIntersectionRange(span.openingMarkupRange, selection) == selection
                || NSIntersectionRange(span.closingMarkupRange, selection) == selection
        }
    }

    private func trimBoundary(
        at location: Int, envelopes: [MarkdownSpan], fromLeft: Bool, limit: Int, crossedSpans: [MarkdownSpan]
    ) -> (location: Int, spaces: String, envelopes: [MarkdownSpan]) {
        guard let inner = envelopes.last else { return (location, "", envelopes) }
        var trimmed = location
        if fromLeft {
            let stop = min(limit, NSMaxRange(inner.contentRange))
            while trimmed < stop, Boundaries.isSeparator(source.character(at: trimmed)) { trimmed += 1 }
        } else {
            let stop = max(limit, inner.contentRange.location)
            while trimmed > stop, Boundaries.isSeparator(source.character(at: trimmed - 1)) { trimmed -= 1 }
        }
        let spaces = source.substring(with: NSRange(location: min(location, trimmed), length: abs(location - trimmed)))
        let boundary = Boundaries.boundary(trimmed, in: crossedSpans, source: source, exitsLiteral: false)
        return (boundary, spaces, Boundaries.envelopes(at: boundary, in: crossedSpans, source: source))
    }

    private func open(_ spans: [MarkdownSpan]) -> String {
        spans.map { source.substring(with: $0.openingMarkupRange) }.joined()
    }

    private func emphasisMarker(in delimiter: String) -> UInt16? {
        guard let marker = delimiter.utf16.first, marker == 0x2A || marker == 0x5F else { return nil }
        return marker
    }

    private func underscored(_ span: MarkdownSpan) -> Bool {
        span.openingMarkupRange.length > 0 && source.character(at: span.sourceRange.location) == 0x5F
    }

    private func scalarBefore(_ location: Int) -> Unicode.Scalar? {
        guard location > 0 else { return nil }
        return source.substring(with: source.rangeOfComposedCharacterSequence(at: location - 1)).unicodeScalars.last
    }

    private func scalarAt(_ location: Int) -> Unicode.Scalar? {
        guard location < source.length else { return nil }
        return source.substring(with: source.rangeOfComposedCharacterSequence(at: location)).unicodeScalars.first
    }

    private func escapeBeforeCloser(_ closer: String, at location: Int) -> String {
        !closer.isEmpty && !Boundaries.trailingBackslashCount(before: location, in: source).isMultiple(of: 2)
            ? "\\"
            : ""
    }

    private func isReferenceLink(_ span: MarkdownSpan) -> Bool {
        guard case .link = span.kind, span.openingMarkupRange.length > 0,
              span.closingMarkupRange.length > 0 else { return false }
        return source.character(at: span.openingMarkupRange.location) == 0x5B
            && !source.substring(with: span.closingMarkupRange).hasPrefix("](")
    }

    private func definitionsCopied(from start: Int, until end: Int) -> ReferenceDefinitions {
        guard spans.contains(where: isReferenceLink) else { return ReferenceDefinitions() }
        let copiedBlocks = document.blocks.filter { block in
            block.sourceRange.location >= start && NSMaxRange(block.sourceRange) <= end
        }
        return MarkdownParser().parseReferenceDefinitions(document.source, blocks: copiedBlocks)
    }

    private func clipboardCloser(for span: MarkdownSpan, keeping definitions: ReferenceDefinitions) -> String {
        let original = source.substring(with: span.closingMarkupRange)
        guard case .link(let destination, let title) = span.kind, isReferenceLink(span) else { return original }
        let closer = Boundaries.closer(for: span, in: source)
        if closer.hasPrefix("]["), closer.hasSuffix("]"),
           let label = MarkdownParser().normalizedReferenceLabel(String(closer.dropFirst(2).dropLast())),
           definitions.destinationsByLabel[label] == destination, definitions.titlesByLabel[label] == title {
            let isComplete = span.sourceRange.location >= selection.location
                && NSMaxRange(span.sourceRange) <= NSMaxRange(selection)
            return isComplete ? original : closer
        }
        let url = MarkdownInlineEditor.markdownDestinationLiteral(destination)
        let label = title.map { title in
            let escaped = title.reduce(into: "") { result, character in
                if ["\\", "\"", "(", ")"].contains(character) { result.append("\\") }
                result.append(character)
            }
            return " \"" + escaped + "\""
        } ?? ""
        return "](\(url)\(label))"
    }

    private func clipboardBody(from start: Int, to end: Int, keeping definitions: ReferenceDefinitions) -> String {
        var text = ""
        var cursor = start
        let references = spans.filter { isReferenceLink($0) }
            .sorted { $0.closingMarkupRange.location < $1.closingMarkupRange.location }
        for span in references {
            let range = span.closingMarkupRange
            guard range.location >= cursor, NSMaxRange(range) <= end else { continue }
            let closer = clipboardCloser(for: span, keeping: definitions)
            guard closer != source.substring(with: range) else { continue }
            text += source.substring(with: NSRange(location: cursor, length: range.location - cursor)) + closer
            cursor = NSMaxRange(range)
        }
        return text + source.substring(with: NSRange(location: cursor, length: end - cursor))
    }
}
