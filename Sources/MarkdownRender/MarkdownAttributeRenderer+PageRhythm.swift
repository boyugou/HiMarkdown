import MarkdownCore
import PlatformKit

extension MarkdownAttributeRenderer {
    /// Places the blocks after each one has its own look: the text of list items, the inside of
    /// quotes and callouts, and the distances between neighbors.
    func layOutPage(
        _ attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex?,
        width: CGFloat,
        activeRanges: [NSRange],
        restrictedTo: NSRange?
    ) {
        let source = document.source as NSString
        applyQuotedText(
            to: attributed, blocks: blocks, blockIndex: blockIndex, source: source, width: width,
            activeRanges: activeRanges, restrictedTo: restrictedTo
        )
        applyPageRhythm(
            to: attributed, blocks: blocks, blockIndex: blockIndex, spans: document.spans, source: source,
            activeRanges: activeRanges, restrictedTo: restrictedTo
        )
    }

    /// Gives neighboring blocks the space `MarkdownPageRhythm` asks for. The styles of the blocks
    /// bring no space of their own, except for the padding inside a panel.
    ///
    /// A gap depends on the two blocks next to it and on the lines between them, so a render of
    /// these lines gives the same result as a render of the whole document.
    func applyPageRhythm(
        to attributed: NSMutableAttributedString,
        blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex?,
        spans: [MarkdownSpan],
        source: NSString,
        activeRanges: [NSRange],
        restrictedTo: NSRange?
    ) {
        let rhythm = MarkdownPageRhythm(metrics: metrics)
        let page = MarkdownPageReader(blocks: blocks, source: source, renderer: self)
        var lists = MarkdownListIndent.DepthResolver(source: source)
        // A blank block excludes its line break. Two units before the window still find a blank
        // line whose CRLF the window splits.
        let window = restrictedTo.map { NSRange(location: max(0, $0.location - 2), length: $0.length + 2) }
        let indices = window.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? blocks.indices
        for index in indices {
            let block = blocks[index]
            let line = source.lineRange(for: NSRange(location: block.sourceRange.location, length: 0))
            if let restrictedTo {
                if line.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(line, restrictedTo) { continue }
            }
            if block.kind == .blank {
                guard line.length > block.sourceRange.length,
                      let gap = page.height(ofBlankLineAt: index, rhythm: rhythm),
                      itemAroundLineAfterHardBreak(
                          at: index, in: blocks, spans: spans, source: source, lists: &lists
                      ) == nil else { continue }
                // A newly editable line below a table of contents keeps the size of its text.
                if index > 0, blocks[index - 1].kind == .tableOfContents,
                   activeRanges.contains(where: { $0.length == 0 && NSLocationInRange($0.location, line) }) { continue }
                attributed.addAttributes(emptyLineAttributes(height: gap), range: line)
            } else {
                attributed.addParagraphSpace(before: page.gap(aboveBlockAt: index, rhythm: rhythm), in: line)
            }
        }
    }

    /// The style of text typed on the empty line at the end of a document whose blocks are
    /// `blocks`. That line has no character that could hold a style.
    public func lastLineTypingAttributes(after blocks: [MarkdownBlock], in source: NSString)
        -> [NSAttributedString.Key: Any] {
        let gap = MarkdownPageReader(blocks: blocks, source: source, renderer: self)
            .gapAboveLastLine(rhythm: MarkdownPageRhythm(metrics: metrics))
        return paragraphTypingAttributes(gap: gap)
    }

    public var gapAfterPanel: CGFloat {
        MarkdownPageRhythm(metrics: metrics).gap(from: .panel, to: .text(inItem: false), acrossEmptyLine: true)
    }

    public func gapAfterGeneratedBlock(in text: NSAttributedString, endingAt end: Int) -> CGFloat {
        guard end > 0, end <= text.length else { return 0 }
        let above: MarkdownPageRhythm.Role
        if text.attribute(.hiMarkdownThematicBreakLine, at: end - 1, effectiveRange: nil) != nil {
            above = .rule
        } else if text
            .attribute(.hiMarkdownCodeFenceEdge, at: end - 1, effectiveRange: nil) as? MarkdownCodeFenceEdge ==
            .closing {
            let source = text.string as NSString
            let line = source.lineRange(for: NSRange(location: end - 1, length: 0))
            above = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source).depth > 0 ? .quote : .panel
        } else { return 0 }
        return MarkdownPageRhythm(metrics: metrics).gap(from: above, to: .text(inItem: false), acrossEmptyLine: false)
    }

    /// Match the eventual paragraph while an input method owns the draft.
    /// There is no parse of the provisional text to style the blank line.
    public func provisionalParagraphBreaks(_ breaks: String, beforePanel: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString(string: breaks, attributes: bodyTypingAttributes)
        let source = breaks as NSString
        let firstLine = source.lineRange(for: NSRange(location: 0, length: 0))
        if firstLine.length < source.length {
            let gap = beforePanel
                ? MarkdownPageRhythm(metrics: metrics)
                    .gap(from: .text(inItem: false), to: .panel, acrossEmptyLine: true)
                : gapAfterPanel
            let blank = NSRange(location: firstLine.length, length: source.length - firstLine.length)
            result.addAttributes(emptyLineAttributes(height: gap), range: blank)
        }
        return result
    }

    /// An empty line that is the gap between two blocks. It has no caret of its own.
    func emptyLineAttributes(height: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = max(0.01, height)
        paragraph.maximumLineHeight = max(0.01, height)
        return [
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownParagraphSeparatorBlank: true,
            .paragraphStyle: paragraph
        ]
    }
}

extension NSMutableAttributedString {
    /// Moves the lines in `range` in from both edges.
    func insetParagraphs(leading: CGFloat, trailing: CGFloat = 0, in range: NSRange) {
        guard leading != 0 || trailing != 0 else { return }
        changeParagraphs(in: range) {
            $0.firstLineHeadIndent += leading
            $0.headIndent += leading
            $0.tailIndent -= trailing
            if leading != 0, $0.tabStops != NSParagraphStyle.default.tabStops {
                $0.tabStops = $0.tabStops.map {
                    NSTextTab(textAlignment: $0.alignment, location: $0.location + leading, options: $0.options)
                }
            }
        }
    }

    func addParagraphSpace(before: CGFloat = 0, after: CGFloat = 0, in range: NSRange) {
        guard before != 0 || after != 0 else { return }
        changeParagraphs(in: range) {
            $0.paragraphSpacingBefore += before
            $0.paragraphSpacing += after
        }
    }

    func changeParagraphs(in range: NSRange, _ change: (NSMutableParagraphStyle) -> Void) {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: length))
        enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
            let current = value as? NSParagraphStyle ?? .default
            guard let style = current.mutableCopy() as? NSMutableParagraphStyle else { return }
            change(style)
            addAttribute(.paragraphStyle, value: style, range: run)
        }
    }
}
