import AppKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextView {
    /// The source range of a frozen quoted (blockquote) table containing
    /// `location`, or nil when the caret is not inside one.
    ///
    /// A quoted table renders as a grid the same way a top-level table does, but
    /// its `> `-prefixed rows are not recognized by
    /// `MarkdownTableEditor.parseTableBlock` (which the top-level detector uses),
    /// so this finds the run by line-walking the source: a contiguous block of
    /// `>`-prefixed lines whose stripped content is a table row, including at
    /// least one separator. The installed `caretSkipsBlock` carrier glyph is the
    /// authoritative gate — it exists only when the renderer actually froze the
    /// run into a grid (a table too wide to fit stays as editable source).
    func frozenQuotedTableBlock(containing location: Int) -> NSRange? {
        guard let textStorage, textStorage.length > 0, location >= 0, location <= textStorage.length else { return nil }
        let ns = string as NSString
        let probe = max(0, min(location, ns.length - 1))
        guard isQuotedTableRowLine(atLineStart: lineStart(of: probe, in: ns), in: ns) else { return nil }

        var runStart = lineStart(of: probe, in: ns)
        while runStart > 0 {
            let prevStart = lineStart(of: runStart - 1, in: ns)
            guard isQuotedTableRowLine(atLineStart: prevStart, in: ns) else { break }
            runStart = prevStart
        }

        var lastLineStart = runStart
        var lineCount = 0
        var sawSeparator = false
        var cursor = runStart
        while cursor < ns.length, isQuotedTableRowLine(atLineStart: cursor, in: ns) {
            lastLineStart = cursor
            lineCount += 1
            if isQuotedSeparatorLine(atLineStart: cursor, in: ns) { sawSeparator = true }
            cursor = lineEnd(of: cursor, in: ns)
        }
        guard lineCount >= 2, sawSeparator else { return nil }

        let blockRange = NSRange(location: runStart, length: lineContentsEnd(of: lastLineStart, in: ns) - runStart)
        let carrierLoc = NSMaxRange(MarkdownBlockquote.markerRun(atLineStart: runStart, in: ns).range)
        guard carrierLoc < textStorage.length,
              let glyph = textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrierLoc, effectiveRange: nil) as? MarkdownBlockImageGlyph,
              glyph.caretSkipsBlock,
              NSLocationInRange(location, blockRange) || location == NSMaxRange(blockRange) else {
            return nil
        }
        return blockRange
    }

    private func isQuotedTableRowLine(atLineStart start: Int, in ns: NSString) -> Bool {
        guard let inner = quotedLineInner(atLineStart: start, in: ns) else { return false }
        return MarkdownTableModel.isTableRow(inner)
    }

    private func isQuotedSeparatorLine(atLineStart start: Int, in ns: NSString) -> Bool {
        guard let inner = quotedLineInner(atLineStart: start, in: ns) else { return false }
        return MarkdownTableLineClassifier.isSeparatorShaped(inner)
    }

    /// The content of a `>`-prefixed line after its blockquote marker run, or nil
    /// when the line is not a blockquote line.
    private func quotedLineInner(atLineStart start: Int, in ns: NSString) -> String? {
        let marker = MarkdownBlockquote.markerRun(atLineStart: start, in: ns)
        guard marker.depth > 0 else { return nil }
        let innerStart = NSMaxRange(marker.range)
        let contentsEnd = lineContentsEnd(of: start, in: ns)
        guard innerStart <= contentsEnd else { return nil }
        return ns.substring(with: NSRange(location: innerStart, length: contentsEnd - innerStart))
    }

    private func lineStart(of loc: Int, in ns: NSString) -> Int {
        var start = 0
        ns.getLineStart(&start, end: nil, contentsEnd: nil, for: NSRange(location: max(0, min(loc, ns.length)), length: 0))
        return start
    }

    private func lineEnd(of loc: Int, in ns: NSString) -> Int {
        var end = 0
        ns.getLineStart(nil, end: &end, contentsEnd: nil, for: NSRange(location: max(0, min(loc, ns.length)), length: 0))
        return end
    }

    private func lineContentsEnd(of loc: Int, in ns: NSString) -> Int {
        var contentsEnd = 0
        ns.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: max(0, min(loc, ns.length)), length: 0))
        return contentsEnd
    }
}
