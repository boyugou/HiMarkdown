import PlatformKit
import MarkdownCore

/// Renders a fenced code block written inside a blockquote (`> ```lang … > ```)
/// as a code panel, keeping the quote's indent and left bar. Renderer-only: it
/// runs as a post-pass over the source-ordered blocks and restyles runs of
/// `.quote` lines whose stripped content forms a fenced code block, so the parser
/// and the `.quote`-block-driven quote bars are untouched. The `>` markers are
/// already concealed by `styleQuoteBlock`; this pass adds the code font, the code
/// panel, and a code paragraph style offset by the quote indent, and conceals the
/// fence-delimiter lines.
public extension MarkdownAttributeRenderer {
    func styleQuotedFencedCodeRuns(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        source: String,
        restrictedTo: NSRange?
    ) {
        let ns = source as NSString
        var i = 0
        while i < orderedBlocks.count {
            guard orderedBlocks[i].kind == .quote else { i += 1; continue }
            var runEnd = i
            while runEnd < orderedBlocks.count, orderedBlocks[runEnd].kind == .quote { runEnd += 1 }
            styleQuotedFencesInRun(orderedBlocks, from: i, to: runEnd, attributed: attributed, source: ns, restrictedTo: restrictedTo)
            i = runEnd
        }
    }

    /// Removes the `.hiMarkdownInlineCode` badge marker from every code-block
    /// panel span. A fenced code block written inside a blockquote or callout
    /// has its body inline-parsed rather than block-parsed, so the ` ``` `
    /// delimiters read as an inline-code span and `applyInlineStyles` stamps
    /// `.hiMarkdownInlineCode` across the whole code body. The unified code panel
    /// already draws the code surface, so that marker only makes the editor's
    /// per-line inline-code pill paint over the panel — a run of faint gray
    /// horizontal stripes. A code panel and an inline-code badge must never
    /// coexist; this enforces that invariant regardless of quote/callout nesting
    /// depth. Runs after inline styling and the alert-body code pass so both the
    /// quote and callout panels are installed.
    func stripInlineCodeInsideCodePanels(to attributed: NSMutableAttributedString, restrictedTo: NSRange?) {
        let full = NSRange(location: 0, length: attributed.length)
        let scope = restrictedTo.map { NSIntersectionRange($0, full) } ?? full
        guard scope.length > 0 else { return }
        attributed.enumerateAttribute(.hiMarkdownCodeBlock, in: scope) { value, range, _ in
            guard value is MarkdownCodeBlockBackground, range.length > 0 else { return }
            attributed.removeAttribute(.hiMarkdownInlineCode, range: range)
        }
    }

    private func styleQuotedFencesInRun(
        _ blocks: [MarkdownBlock], from runStart: Int, to runEnd: Int,
        attributed: NSMutableAttributedString, source ns: NSString, restrictedTo: NSRange?
    ) {
        var j = runStart
        while j < runEnd {
            guard let openInner = quotedInnerRange(of: blocks[j], source: ns) else { j += 1; continue }
            let openInfo = quotedFenceInfo(openInner, source: ns)
            guard openInfo.isFence else { j += 1; continue }
            var close: Int?
            var k = j + 1
            while k < runEnd {
                if let innerK = quotedInnerRange(of: blocks[k], source: ns),
                   quotedFenceInfo(innerK, source: ns).isFence {
                    close = k; break
                }
                k += 1
            }
            guard let closeIdx = close else { j += 1; continue }
            applyQuotedCodeStyling(blocks, open: j, close: closeIdx, language: openInfo.language,
                                   attributed: attributed, source: ns, restrictedTo: restrictedTo)
            j = closeIdx + 1
        }
    }

    private func applyQuotedCodeStyling(
        _ blocks: [MarkdownBlock], open: Int, close: Int, language: String,
        attributed: NSMutableAttributedString, source ns: NSString, restrictedTo: NSRange?
    ) {
        let depth = MarkdownBlockquote.markerRun(atLineStart: blocks[open].sourceRange.location, in: ns).depth
        let quoteIndent = MarkdownAttributeRenderer.quoteIndentStep * CGFloat(max(1, depth))
        let background = codeBlockBackground(blockOriginID: blocks[open].sourceRange.location,
                                             language: language.isEmpty ? nil : language,
                                             leadingInset: quoteIndent)
        let paragraph = quotedCodeParagraphStyle(quoteDepth: depth)
        let codeFontForBlock = codeFont(ofSize: CGFloat(settings.bodyFontSize) - 1.5)
        let full = NSRange(location: 0, length: attributed.length)
        // Apply the panel background + code paragraph to the WHOLE contiguous
        // block span (open fence through close fence, newlines included) so
        // `.hiMarkdownCodeBlock` is ONE run that draws as a single panel.
        // Applying it per-line left the inter-line newlines un-attributed, which
        // split the run into per-line panels whose borders read as horizontal
        // stripes inside the quote/callout. Mirrors how a top-level fenced block
        // tags its whole `sourceRange`.
        let blockSpan = NSIntersectionRange(
            NSRange(location: blocks[open].sourceRange.location,
                    length: NSMaxRange(blocks[close].sourceRange) - blocks[open].sourceRange.location),
            full
        )
        if blockSpan.length > 0, restrictedTo.map({ MarkdownRenderRange.intersects(blockSpan, $0) }) ?? true {
            attributed.addAttributes([.hiMarkdownCodeBlock: background, .paragraphStyle: paragraph], range: blockSpan)
        }
        for idx in open...close {
            guard let inner = quotedInnerRange(of: blocks[idx], source: ns) else { continue }
            let line = NSIntersectionRange(blocks[idx].sourceRange, full)
            guard line.length > 0,
                  restrictedTo.map({ MarkdownRenderRange.intersects(line, $0) }) ?? true else { continue }
            let innerClamped = NSIntersectionRange(inner, full)
            guard innerClamped.length > 0 else { continue }
            // The quote pass may have interpreted a literal code line as a
            // heading or list. Only the outer quote markers stay frozen.
            attributed.removeAttribute(.hiMarkdownATXHeadingHasTitle, range: line)
            attributed.removeAttribute(.hiMarkdownFrozenBlockMarkup, range: innerClamped)
            if idx == open || idx == close {
                attributed.addAttributes([.foregroundColor: PlatformColor.clear,
                                          .font: PlatformFont.systemFont(ofSize: 0.1)], range: innerClamped)
            } else {
                attributed.addAttributes([.font: codeFontForBlock,
                                          .foregroundColor: codeBlockForegroundColor()], range: innerClamped)
            }
        }
    }

    private func quotedCodeParagraphStyle(quoteDepth: Int) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.25
        paragraph.paragraphSpacing = 1
        paragraph.lineBreakMode = settings.wrapsCodeBlockLines ? .byCharWrapping : .byClipping
        let quoteIndent = MarkdownAttributeRenderer.quoteIndentStep * CGFloat(max(1, quoteDepth))
        let inset = quoteIndent + MarkdownCodeBlockMetrics.sourceHorizontalInset
        paragraph.headIndent = inset
        paragraph.firstLineHeadIndent = inset
        // Mirror the quote indent on the trailing edge too, so wrapped code text
        // stays inside the panel whose right edge is now inset by the same amount
        // (see codeBlockPanels). A bare -sourceHorizontalInset tail would let text
        // run past the narrowed panel's right border.
        paragraph.tailIndent = -inset
        return paragraph
    }

    private func quotedInnerRange(of block: MarkdownBlock, source ns: NSString) -> NSRange? {
        guard block.kind == .quote else { return nil }
        let marker = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: ns)
        let innerStart = NSMaxRange(marker.range)
        let lineEnd = NSMaxRange(block.sourceRange)
        guard innerStart <= lineEnd, lineEnd <= ns.length else { return nil }
        return NSRange(location: innerStart, length: lineEnd - innerStart)
    }

    /// Whether the stripped quote line is a code fence (3+ leading backticks), and
    /// the language text following the backticks (empty for a bare/closing fence).
    private func quotedFenceInfo(_ inner: NSRange, source ns: NSString) -> (isFence: Bool, language: String) {
        var i = inner.location
        let end = NSMaxRange(inner)
        while i < end, ns.character(at: i) == 0x20 || ns.character(at: i) == 0x09 { i += 1 }
        var ticks = 0
        while i + ticks < end, ns.character(at: i + ticks) == 0x60 { ticks += 1 }
        guard ticks >= 3 else { return (false, "") }
        let langStart = i + ticks
        let info = ns.substring(with: NSRange(location: langStart, length: end - langStart))
        let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return (true, language)
    }
}
