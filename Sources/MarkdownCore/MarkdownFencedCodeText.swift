import Foundation

extension MarkdownBlock {
    /// Whether the block starts behind other text of its line: fenced code behind the marker of a
    /// list item, or the text behind a comment.
    public func startsWithinLine(of source: NSString) -> Bool {
        let start = sourceRange.location
        guard start > 0, start < source.length else { return false }
        return source.character(at: start - 1) != 0x0A && source.character(at: start - 1) != 0x0D
    }

    /// The text of fenced code, for everything that takes the code out of the document. A fence in
    /// a list item or with up to three spaces before it is indented together with its code, so each
    /// line loses as much indentation as the fence has.
    public func fencedCodeText(in source: NSString) -> String {
        let text = source.substring(with: contentRange)
        let line = source.lineRange(for: NSRange(location: sourceRange.location, length: 0))
        let column = startsWithinLine(of: source)
            ? MarkdownListMarkerGeometry(in: source, line: line)?.contentColumn ?? 0
            : MarkdownListMarkerGeometry.leadingIndent(in: source, line: line).column
        guard column > 0, !text.isEmpty else { return text }

        let code = text as NSString
        var result = ""
        for line in SourceLineIndex(text).lines {
            let start = line.contentRange.location
            let removed = NSRange(
                location: start,
                length: MarkdownListMarkerGeometry.leadingLength(in: code, line: line.contentRange, column: column)
            )
            // A tab can reach past the column. The part beyond it stays, as spaces.
            let width = MarkdownListMarkerGeometry.leadingIndent(in: code, line: removed).column
            result += String(repeating: " ", count: max(0, width - column))
            let rest = NSMaxRange(removed)
            result += code.substring(with: NSRange(location: rest, length: NSMaxRange(line.fullRange) - rest))
        }
        return result
    }
}

extension [MarkdownBlock] {
    /// The blocks without the lines of fenced code, which the parser lists beside the block that
    /// holds them. The item of a list whose text is a fence starts before the code, so it stays.
    public func withoutLinesOfFencedCode() -> [MarkdownBlock] {
        func isFencedCode(_ block: MarkdownBlock) -> Bool {
            if case .fencedCodeBlock = block.kind { true } else { false }
        }
        let code = MarkdownRangeOverlapIndex(filter(isFencedCode).map(\.sourceRange))
        guard !code.isEmpty else { return self }
        return filter { block in
            isFencedCode(block)
                || !code.intersects(NSRange(location: block.sourceRange.location, length: 1))
        }
    }
}
