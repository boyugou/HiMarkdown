import Foundation

/// Code in a quote that is indented instead of fenced: `>     code`. Its lines stay lines of the
/// quote, like those of a quoted fence.
package enum MarkdownQuotedIndentedCode {
    /// The runs of `rows` that hold indented code. An indented line is code only below an empty
    /// line, a heading or the like, and not in a list item of the quote, so the text of the quote
    /// is read as a document of its own.
    package static func runs(
        in blocks: [MarkdownBlock], rows: Range<Int>, source: NSString
    ) -> [ClosedRange<Int>] {
        var result: [ClosedRange<Int>] = []
        var start = rows.lowerBound
        while start < rows.upperBound {
            let depth = markers(of: blocks[start], in: source).depth
            var end = start
            var mayHoldCode = false
            // The title of a callout is not in `rows`. The line below it goes on with its paragraph.
            let hasTitle = start == rows.lowerBound && isBelowText(blocks[start], depth: depth, in: source)
            var texts = hasTitle ? ["title"] : []
            while end < rows.upperBound {
                let marker = markers(of: blocks[end], in: source)
                guard marker.depth == depth else { break }
                let text = NSRange(
                    location: NSMaxRange(marker.range),
                    length: max(0, NSMaxRange(blocks[end].sourceRange) - NSMaxRange(marker.range))
                )
                if MarkdownListMarkerGeometry.leadingIndent(in: source, line: text).column >= 4 { mayHoldCode = true }
                texts.append(source.substring(with: text).trimmingCharacters(in: .newlines))
                end += 1
            }
            if mayHoldCode, depth > 0 {
                let first = hasTitle ? start - 1 : start
                result += codeRuns(in: texts).map { ($0.lowerBound + first)...($0.upperBound + first) }
            }
            start = max(end, start + 1)
        }
        return result
    }

    /// Whether a `>` in `text` stands before enough white space for code. A test that costs little
    /// and misses no code.
    static func mayBeIn(_ text: String) -> Bool {
        // The spaces since a `>`, or nil behind anything else.
        var spaces: Int?
        for byte in text.utf8 {
            switch (byte, spaces) {
            case (UInt8(ascii: ">"), _): spaces = 0
            case (UInt8(ascii: "\t"), .some): return true
            case (UInt8(ascii: " "), let count?):
                // The first one belongs to the marker.
                if count == 4 { return true }
                spaces = count + 1
            default: spaces = nil
            }
        }
        return false
    }

    private static func isBelowText(_ block: MarkdownBlock, depth: Int, in source: NSString) -> Bool {
        let start = source.lineRange(for: NSRange(location: block.sourceRange.location, length: 0)).location
        guard start > 0 else { return false }
        let above = source.lineRange(for: NSRange(location: start - 1, length: 0))
        let marker = MarkdownBlockquote.markerRun(atLineStart: above.location, in: source)
        guard marker.depth == depth, NSMaxRange(marker.range) <= NSMaxRange(above) else { return false }
        let text = NSRange(location: NSMaxRange(marker.range), length: NSMaxRange(above) - NSMaxRange(marker.range))
        return source.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, range: text).location != NSNotFound
    }

    private static func markers(of block: MarkdownBlock, in source: NSString) -> MarkdownBlockquote.MarkerRun {
        MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: source)
    }

    /// The runs of lines that are indented code, with the blank lines between them.
    private static func codeRuns(in lines: [String]) -> [ClosedRange<Int>] {
        var rowByStart: [Int: Int] = [:]
        var location = 0
        for (row, line) in lines.enumerated() {
            rowByStart[location] = row
            location += line.utf16.count + 1
        }
        var runs: [ClosedRange<Int>] = []
        let blocks = MarkdownParser().parseBlocks(lines.joined(separator: "\n"))
        let code = blocks.withoutLinesOfFencedCode().filter { $0.kind == .indentedCodeBlock }
            .compactMap { rowByStart[$0.sourceRange.location] }.sorted()
        for row in code {
            if let last = runs.last, lines[last.upperBound + 1..<row].allSatisfy({ $0.allSatisfy(\.isWhitespace) }) {
                runs[runs.count - 1] = last.lowerBound...row
            } else {
                runs.append(row...row)
            }
        }
        return runs
    }
}
