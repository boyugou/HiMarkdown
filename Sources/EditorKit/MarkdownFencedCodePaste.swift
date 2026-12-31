import Foundation
import MarkdownCore
import MarkdownRender

public enum MarkdownFencedCodePaste {
    /// A stale presentation needs a fresh parse only if the pasted source
    /// could contain a closing fence at one of the actual edit destinations.
    public static func couldCreateCloser(
        in source: NSString, replacementsInSourceOrder: [(range: NSRange, replacement: String)]
    ) -> Bool {
        longestCloser(in: source, after: replacementsInSourceOrder, for: nil) >= 3
    }

    public typealias Replacement = (range: NSRange, replacement: String)

    public struct Plan {
        public var contents: [Replacement]
        public var boundaries: [Replacement]
    }

    struct Fence {
        let range: NSRange
        let body: NSRange
        let opening: MarkdownCodeFence
        /// The closing fence, without the markers of a quote.
        let closing: NSRange?
        let quoteDepth: Int

        func containsBodyEdit(_ range: NSRange, source: NSString) -> Bool {
            guard MarkdownBlockEditor.isValidSelectionRange(range, in: source),
                  range.location >= body.location, NSMaxRange(range) <= NSMaxRange(body) else { return false }
            guard quoteDepth > 0 else { return true }
            let line = source.lineRange(for: NSRange(location: range.location, length: 0))
            let markers = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
            return markers.depth >= quoteDepth && range.location >= NSMaxRange(markers.range)
        }
    }

    public static func containsQuotedCode(
        at location: Int, source: NSString, sourceOrderedBlocks blocks: [MarkdownBlock]
    ) -> Bool {
        let caret = NSRange(location: location, length: 0)
        return quotedFences(in: blocks, source: source, near: caret).contains { $0.containsBodyEdit(
            caret,
            source: source
        ) }
    }

    /// Preserve the source of a literal paste while keeping it inside the
    /// displayed code block. Work from the actual edited physical lines.
    public static func plan(
        in source: NSString, blocks: [MarkdownBlock], replacementsInSourceOrder replacements: [Replacement]
    ) -> Plan {
        guard let first = replacements.first, let last = replacements.last else { return Plan(
            contents: [],
            boundaries: []
        ) }
        let envelope = NSUnionRange(first.range, last.range)
        func isTouched(_ block: NSRange, _ body: NSRange) -> Bool {
            block.location <= NSMaxRange(envelope)
                && envelope.location <= max(NSMaxRange(block), NSMaxRange(body))
        }
        let topLevel = blocks.compactMap { block -> Fence? in
            guard case .fencedCodeBlock = block.kind, let opening = block.markupRange else { return nil }
            let runsToEnd = block.trailingMarkupRange == nil && NSMaxRange(block.sourceRange) + 2 >= source.length
            let bodyEnd = runsToEnd ? source.length : NSMaxRange(block.contentRange)
            let body = NSRange(location: block.contentRange.location, length: bodyEnd - block.contentRange.location)
            guard NSMaxRange(opening) < body.location,
                  block.trailingMarkupRange?.location != body.location,
                  isTouched(block.sourceRange, body),
                  let fence = MarkdownCodeFence(opening: block, in: source) else { return nil }
            let range = NSRange(
                location: block.sourceRange.location,
                length: max(NSMaxRange(block.sourceRange), bodyEnd) - block.sourceRange.location
            )
            return Fence(range: range, body: body, opening: fence, closing: block.trailingMarkupRange, quoteDepth: 0)
        }
        let fences = topLevel + quotedFences(in: blocks, source: source, near: envelope)
        var plan = Plan(contents: replacements, boundaries: [])
        for fence in fences {
            let touching = replacements.indices.filter { index in
                let range = replacements[index].range
                if range.length == 0 {
                    return NSLocationInRange(range.location, fence.range)
                        || (fence.closing == nil && range.location == NSMaxRange(fence.body))
                }
                return NSIntersectionRange(range, fence.range).length > 0
            }
            // An edit reaching the delimiter is an explicit source edit.
            guard !touching.isEmpty,
                  touching.allSatisfy({ fence.containsBodyEdit(replacements[$0].range, source: source) })
            else { continue }
            for index in touching {
                let edit = replacements[index]
                if fence.opening.endsWithItem {
                    plan.contents[index].replacement = MarkdownListItemCode.indenting(
                        edit.replacement, over: edit.range, toColumn: fence.opening.itemColumn, in: source
                    )
                } else if fence.quoteDepth > 0 {
                    let end = NSMaxRange(edit.range)
                    let leavesQuotePrefix = end < NSMaxRange(fence.body) &&
                        source.lineRange(for: NSRange(location: end, length: 0)).location == end
                    plan.contents[index].replacement = quotingNewLines(
                        in: edit.replacement,
                        prefix: String(repeating: "> ", count: fence.quoteDepth),
                        leavesQuotePrefix: leavesQuotePrefix
                    )
                }
            }

            let opener = fence.opening
            let collision = longestCloser(
                in: source,
                after: touching.map { plan.contents[$0] },
                for: opener,
                quoteDepth: fence.quoteDepth
            )
            guard collision >= opener.count else { continue }
            let delimiter = String(repeating: String(opener.text.prefix(1)), count: collision + 1)
            plan.boundaries.append((NSRange(location: opener.location, length: opener.count), delimiter))
            if let closing = fence.closing {
                let closer = markerRun(in: closing, of: source)
                if closer.length < collision + 1 { plan.boundaries.append((closer, delimiter)) }
            }
        }
        return plan
    }

    static func quotedFences(in blocks: [MarkdownBlock], source: NSString, near range: NSRange) -> [Fence] {
        func isNear(_ candidate: NSRange) -> Bool {
            candidate.location <= NSMaxRange(range) && range.location <= NSMaxRange(candidate)
        }
        var result: [Fence] = []
        var row = blocks.startIndex
        while row < blocks.endIndex {
            if blocks[row].kind == .quote {
                let start = row
                while row < blocks.endIndex, blocks[row].kind == .quote { row += 1 }
                let run = start..<row
                if isNear(NSUnionRange(blocks[start].sourceRange, blocks[row - 1].sourceRange)) {
                    appendQuotedFences(in: blocks, rows: run, source: source, to: &result)
                }
            } else {
                let block = blocks[row]
                if case .alert = block.kind, isNear(block.sourceRange) {
                    let body = MarkdownQuotedCodeFence.alertBodyRows(in: block.contentRange, source: source)
                    appendQuotedFences(in: body, rows: body.indices, source: source, to: &result)
                }
                row += 1
            }
        }
        return result.filter { isNear($0.body) }
    }

    private static func appendQuotedFences(
        in blocks: [MarkdownBlock], rows: Range<Int>, source: NSString, to result: inout [Fence]
    ) {
        for frame in MarkdownQuotedCodeFence.closedFences(in: blocks, rows: rows, source: source) {
            let opening = blocks[frame.openingRow]
            let closing = blocks[frame.closingRow]
            guard frame.closingRow > frame.openingRow + 1,
                  let open = MarkdownQuotedCodeFence.innerRange(of: opening, source: source),
                  let fence = MarkdownFenceScanner.fence(
                      onLine: MarkdownBlockEditor.lineContentRange(in: source, lineRange: open), in: source
                  ),
                  let close = MarkdownQuotedCodeFence.innerRange(of: closing, source: source) else { continue }
            let start = NSMaxRange(source.lineRange(for: NSRange(location: opening.sourceRange.location, length: 0)))
            let beforeCloser = NSRange(location: closing.sourceRange.location - 1, length: 0)
            let previousLine = source.lineRange(for: beforeCloser)
            let end = NSMaxRange(MarkdownBlockEditor.lineContentRange(in: source, lineRange: previousLine))
            guard start <= end else { continue }
            let depth = MarkdownBlockquote.markerRun(atLineStart: opening.sourceRange.location, in: source).depth
            result.append(Fence(
                range: frame.sourceRange(in: blocks),
                body: NSRange(location: start, length: end - start),
                opening: fence,
                closing: MarkdownBlockEditor.lineContentRange(in: source, lineRange: close),
                quoteDepth: depth
            ))
        }
    }

    private static func quotingNewLines(in text: String, prefix: String, leavesQuotePrefix: Bool) -> String {
        guard text.contains("\n") || text.contains("\r") else { return text }
        let source = text as NSString
        return SourceLineIndex(text).lines.map { line in
            let followedByNewLine = line.fullRange.length > line.contentRange.length
            let reusesPrefix = leavesQuotePrefix && NSMaxRange(line.fullRange) == source.length
            return source.substring(with: line.fullRange) + (followedByNewLine && !reusesPrefix ? prefix : "")
        }.joined()
    }

    /// The run of markers on a closing fence.
    private static func markerRun(in line: NSRange, of source: NSString) -> NSRange {
        let start = line.location + MarkdownListMarkerGeometry.leadingIndent(in: source, line: line).length
        var end = start
        while end < NSMaxRange(line), source.character(at: end) == source.character(at: start) { end += 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func longestCloser(
        in source: NSString,
        after replacements: [(range: NSRange, replacement: String)],
        for opener: MarkdownCodeFence?, quoteDepth: Int = 0
    ) -> Int {
        // Only lines touched by this paste can become a new closing fence.
        // Merge overlapping line ranges because multiple selections on one
        // line can create a closer together, even if neither would alone.
        var longest = 0
        var groupStart = replacements.startIndex
        var groupRange: NSRange?
        for index in replacements.indices {
            let range = replacements[index].range
            let lines = linesCoveringEdit(range, in: source)
            if let previous = groupRange, lines.location > NSMaxRange(previous) {
                longest = max(longest, longestCloser(
                    in: previous,
                    source: source,
                    replacements: replacements[groupStart..<index],
                    opener: opener,
                    quoteDepth: quoteDepth
                ))
                groupStart = index
                groupRange = lines
            } else {
                groupRange = groupRange.map { NSUnionRange($0, lines) } ?? lines
            }
        }
        if let groupRange {
            longest = max(longest, longestCloser(
                in: groupRange,
                source: source,
                replacements: replacements[groupStart...],
                opener: opener,
                quoteDepth: quoteDepth
            ))
        }
        return longest
    }

    private static func linesCoveringEdit(_ range: NSRange, in source: NSString) -> NSRange {
        // Match the parser's physical lines. NSString's lineRange also
        // splits on Unicode separators, which are ordinary body characters.
        var start = range.location
        if start > 0, start < source.length,
           source.character(at: start - 1) == 0x0D, source.character(at: start) == 0x0A {
            start -= 1
        }
        while start > 0, !isLineEnding(source.character(at: start - 1)) { start -= 1 }

        var end = NSMaxRange(range)
        while end < source.length, !isLineEnding(source.character(at: end)) { end += 1 }
        if end < source.length {
            let isCR = source.character(at: end) == 0x0D
            end += 1
            if isCR, end < source.length, source.character(at: end) == 0x0A { end += 1 }
        }
        return NSRange(location: start, length: end - start)
    }

    private static func isLineEnding(_ utf16Unit: unichar) -> Bool {
        utf16Unit == 0x0A || utf16Unit == 0x0D
    }

    private static func longestCloser(
        in range: NSRange,
        source: NSString,
        replacements: ArraySlice<(range: NSRange, replacement: String)>,
        opener: MarkdownCodeFence?, quoteDepth: Int
    ) -> Int {
        let edited = NSMutableString(string: source.substring(with: range))
        for edit in replacements.reversed() {
            edited.replaceCharacters(
                in: NSRange(location: edit.range.location - range.location, length: edit.range.length),
                with: edit.replacement
            )
        }
        return SourceLineIndex(edited as String).lines.reduce(0) { longest, candidate in
            var content = candidate.contentRange
            if quoteDepth > 0 {
                let markers = MarkdownBlockquote.markerRun(atLineStart: content.location, in: edited)
                guard markers.depth == quoteDepth else { return longest }
                content = NSRange(
                    location: NSMaxRange(markers.range),
                    length: NSMaxRange(content) - NSMaxRange(markers.range)
                )
            }
            let run = markerRun(in: content, of: edited)
            guard run.length >= max(longest, 3) else { return longest }
            // Without a known opener, any line that could close some fence counts.
            let text = NSRange(location: run.location, length: NSMaxRange(content) - run.location)
            let closes = opener.map { $0.isClosed(by: content, in: edited) }
                ?? MarkdownFenceScanner.fence(onLine: text, in: edited)?.isClosed(by: text, in: edited)
            return closes == true ? run.length : longest
        }
    }
}
