import Foundation

/// The parser exposes quoted source as individual rows. Rendering and
/// deletion use the same fence pairing across those rows.
package struct MarkdownQuotedCodeFence {
    package let openingRow: Int
    package let closingRow: Int
    package let language: String?

    package func sourceRange(in blocks: [MarkdownBlock]) -> NSRange {
        NSUnionRange(blocks[openingRow].sourceRange, blocks[closingRow].sourceRange)
    }

    package static func closedFences(
        in blocks: [MarkdownBlock], rows: Range<Int>, source: NSString
    ) -> [MarkdownQuotedCodeFence] {
        var result: [MarkdownQuotedCodeFence] = []
        var pending: (row: Int, depth: Int, fence: (marker: Character, count: Int), language: String?)?
        for row in rows {
            let block = blocks[row]
            let markers = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: source)
            guard markers.depth > 0 else { continue }
            if let opener = pending, markers.depth < opener.depth { pending = nil }
            let start = NSMaxRange(markers.range)
            let end = NSMaxRange(block.sourceRange)
            guard let line = fenceCandidate(in: source, start: start, end: end) else { continue }
            if let opener = pending {
                if markers.depth == opener.depth, MarkdownParser.isFenceCloser(line, forOpener: opener.fence) {
                    result.append(MarkdownQuotedCodeFence(
                        openingRow: opener.row,
                        closingRow: row,
                        language: opener.language
                    ))
                    pending = nil
                }
                continue
            }
            if let fence = MarkdownParser.fenceOpener(inLine: line) {
                let unindented = line.drop { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" }
                let language = unindented.dropFirst(fence.count).split(whereSeparator: \.isWhitespace).first
                    .map(String.init)
                pending = (row, markers.depth, fence, language)
            }
        }
        return result
    }

    private static func fenceCandidate(in source: NSString, start: Int, end: Int) -> String? {
        guard start < end, end <= source.length else { return nil }
        var marker = start
        while marker < end, marker - start <= 3 {
            switch source.character(at: marker) {
            case 0x20, 0x09, 0xFEFF:
                marker += 1
            case 0x60, 0x7E:
                var contentEnd = end
                while contentEnd > marker {
                    let unit = source.character(at: contentEnd - 1)
                    guard unit == 0x0A || unit == 0x0D else { break }
                    contentEnd -= 1
                }
                return source.substring(with: NSRange(location: start, length: contentEnd - start))
            default:
                return nil
            }
        }
        return nil
    }

    package static func innerRange(of block: MarkdownBlock, source: NSString) -> NSRange? {
        guard block.kind == .quote else { return nil }
        let markers = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: source)
        let start = NSMaxRange(markers.range)
        let end = NSMaxRange(block.sourceRange)
        guard start <= end, end <= source.length else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// Alerts parse as a single block. Their body uses the same quoted lines
    /// as ordinary blockquotes to render and edit fenced code.
    package static func alertBodyRows(in content: NSRange, source: NSString) -> [MarkdownBlock] {
        var rows: [MarkdownBlock] = []
        var location = content.location
        while location < NSMaxRange(content) {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            let clamped = NSRange(
                location: line.location,
                length: min(NSMaxRange(line), NSMaxRange(content)) - line.location
            )
            rows.append(MarkdownBlock(kind: .quote, sourceRange: clamped, markupRange: nil, contentRange: clamped))
            location = NSMaxRange(line)
        }
        return rows
    }
}

extension MarkdownParser {
    /// Where the quote lines start that hold fenced code. They stay lines of their quote, but
    /// their text is code, not Markdown. Blocks may be out of source order.
    func quotedCodeLines(in blocks: [MarkdownBlock], source: NSString) -> Set<Int> {
        guard blocks.contains(where: { $0.kind == .quote }) else { return [] }
        let mayHoldFences = ["```", "~~~"].contains { source.range(of: $0).location != NSNotFound }
        let mayHoldIndentedCode = MarkdownQuotedIndentedCode.mayBeIn(source as String)
        guard mayHoldFences || mayHoldIndentedCode else { return [] }
        let ordered = MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks)
        var lines: Set<Int> = []
        var row = 0
        while row < ordered.count {
            guard ordered[row].kind == .quote else { row += 1; continue }
            let start = row
            while row < ordered.count, ordered[row].kind == .quote { row += 1 }
            for fence in MarkdownQuotedCodeFence.closedFences(in: ordered, rows: start..<row, source: source) {
                lines.formUnion(ordered[fence.openingRow...fence.closingRow].map(\.sourceRange.location))
            }
            guard mayHoldIndentedCode else { continue }
            for code in MarkdownQuotedIndentedCode.runs(in: ordered, rows: start..<row, source: source) {
                lines.formUnion(ordered[code].map(\.sourceRange.location))
            }
        }
        return lines
    }

    func quotedCodeRanges(inAlertBody content: NSRange, source: NSString) -> [NSRange] {
        let mayHoldIndentedCode = MarkdownQuotedIndentedCode.mayBeIn(source.substring(with: content))
        guard mayHoldIndentedCode
            || ["```", "~~~"].contains(where: { source.range(of: $0, range: content).location != NSNotFound })
        else { return [] }
        let rows = MarkdownQuotedCodeFence.alertBodyRows(in: content, source: source)
        let fenced = MarkdownQuotedCodeFence.closedFences(in: rows, rows: rows.indices, source: source)
            .map { $0.sourceRange(in: rows) }
        guard mayHoldIndentedCode else { return fenced }
        return fenced + MarkdownQuotedIndentedCode.runs(in: rows, rows: rows.indices, source: source)
            .map { NSUnionRange(rows[$0.lowerBound].sourceRange, rows[$0.upperBound].sourceRange) }
    }
}
