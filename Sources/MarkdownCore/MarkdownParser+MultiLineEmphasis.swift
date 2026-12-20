import Foundation

extension MarkdownParser {
    /// Emphasis-family spans (`strong`, `emphasis`, `strongEmphasis`,
    /// `strikethrough`) whose delimiters pair across a soft line break within a
    /// single paragraph or a single blockquote.
    ///
    /// The single-line emphasis scanner stops at line boundaries, so
    /// `**bold that wraps\nonto the next line**` and the same shape inside a
    /// blockquote stay literal. CommonMark joins a paragraph's (and a
    /// blockquote's) consecutive lines before inline parsing, so emphasis pairs
    /// across the join. This pass reproduces that join locally — scoped to one
    /// maximal run of consecutive `.paragraph` lines or one maximal run of
    /// consecutive `.quote` lines, never across a blank line or into a different
    /// block kind — and reports only the spans the single-line pass could not
    /// already find.
    ///
    /// Returned spans carry raw-source ranges: a span's `sourceRange` runs
    /// contiguously from its opening delimiter to its closing delimiter and may
    /// therefore include the intervening `\n` and, for a blockquote, the `>` /
    /// `> ` continuation prefix of each subsequent line. Those characters are
    /// concealed (blockquote prefix) or rendered as whitespace (`\n`) at display
    /// time, so the contiguous range styles correctly.
    ///
    /// Linear in source length: one pass groups blocks into runs, each run is
    /// joined once, and the existing `emphasisFamilySpans` pass runs over
    /// the joined buffer.
    public func multiLineEmphasisSpans(_ source: String, blocks: [MarkdownBlock]) -> [MarkdownSpan] {
        let wrapped = softBreakSpans(in: source, blocks: blocks, markers: .emphasis) { joined, _ in
            emphasisFamilySpans(joined)
        }
        guard !wrapped.isEmpty else { return [] }
        // Some line endings (e.g. CR in strikethrough) are also accepted by
        // the raw scanner. Leave an already matched range to that pass.
        let rawRanges = Set(emphasisFamilySpans(source).map(\.sourceRange))
        return wrapped.filter { !rawRanges.contains($0.sourceRange) }
    }

    /// Cross-line emphasis spans for inline-only content (a table cell, a
    /// blockquote's `>`-stripped inner source, an alert body, …). The whole
    /// buffer is one logical paragraph, so a soft line break inside it joins for
    /// emphasis pairing. A blank line still splits it into separate paragraphs,
    /// across which emphasis must not pair, so each blank-separated segment is
    /// joined independently.
    ///
    /// Returned spans carry ranges into `text` directly (no `>` stripping is
    /// needed — callers strip continuation prefixes before passing inline
    /// content here).
    public func multiLineInlineEmphasisSpans(_ text: String) -> [MarkdownSpan] {
        guard (text as NSString).rangeOfCharacter(from: .newlines).location != NSNotFound else { return [] }
        let blocks = Self.inlineParagraphBlocks(in: text)
        guard !blocks.isEmpty else { return [] }
        return multiLineEmphasisSpans(text, blocks: blocks)
    }

    /// Synthesizes one `.paragraph` block per source line, except blank lines
    /// (which become `.blank` so they break a paragraph run). The contentRange
    /// is the full line — inline content carries no block markup to strip.
    private static func inlineParagraphBlocks(in text: String) -> [MarkdownBlock] {
        let ns = text as NSString
        var blocks: [MarkdownBlock] = []
        var lineStart = 0
        let length = ns.length
        while lineStart <= length {
            var lineEnd = lineStart
            var contentsEnd = lineStart
            ns.getLineStart(
                &lineStart,
                end: &lineEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: lineStart, length: 0)
            )
            let lineRange = NSRange(location: lineStart, length: lineEnd - lineStart)
            let contentRange = NSRange(location: lineStart, length: contentsEnd - lineStart)
            let isBlank = ns.substring(with: contentRange).allSatisfy { $0 == " " || $0 == "\t" }
            blocks.append(MarkdownBlock(
                kind: isBlank ? .blank : .paragraph,
                sourceRange: lineRange,
                markupRange: nil,
                contentRange: contentRange
            ))
            if lineEnd == lineStart { break }   // no trailing newline; final line consumed
            lineStart = lineEnd
            if lineStart == length { break }    // trailing newline; no further line
        }
        return blocks
    }
}
