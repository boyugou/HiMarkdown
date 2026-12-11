import PlatformKit
import MarkdownCore

extension MarkdownAttributeRenderer {
    /// Only a paragraph's last source line keeps this trailing gap. Interior
    /// soft-wrapped lines are tightened by `tightenSoftWrappedParagraphSpacing`.
    var bodyParagraphSpacing: CGFloat { 7 * CGFloat(settings.bodyFontSize) / 17.0 }

    func bodyParagraphStyle(paragraphSpacing: CGFloat) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        paragraph.paragraphSpacing = paragraphSpacing
        paragraph.maximumLineHeight = CGFloat(settings.bodyFontSize * 1.65)
        return paragraph
    }
}

public extension MarkdownAttributeRenderer {
    /// Indents a list item's lazy continuation line under the item's text instead
    /// of leaving it flush at the margin. Each source line is its own block, so a
    /// continuation line (an indented paragraph directly following a list item,
    /// with no intervening non-list block) parses as a standalone `.paragraph` at
    /// the document margin; give it the list item's content-column indent so it
    /// reads as part of the item. `orderedBlocks` is source-ordered.
    func applyListItemContinuationIndent(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        source: String,
        restrictedTo: NSRange?
    ) {
        let ns = source as NSString
        var listDepths = MarkdownListIndent.DepthResolver(source: ns)
        var pendingItem: MarkdownBlock?
        for block in orderedBlocks {
            switch block.kind {
            case .unorderedListItem, .orderedListItem:
                pendingItem = listMarkerIsCommitted(block, source: ns) ? block : nil
            case .taskListItem:
                pendingItem = block
            case .blank:
                break // a single blank still allows a loose continuation
            case .paragraph:
                let loc = block.sourceRange.location
                let indented = loc < ns.length && (ns.character(at: loc) == 0x20 || ns.character(at: loc) == 0x09)
                guard let item = pendingItem, indented else {
                    pendingItem = nil
                    continue
                }
                if restrictedTo.map({ MarkdownRenderRange.intersects(block.sourceRange, $0) }) ?? true {
                    let indent = listIndent(base: listBaseIndent, depth: listDepths.depth(of: item.markupRange)) + bulletBoxWidth
                    attributed.addAttribute(.paragraphStyle,
                                            value: listParagraphStyle(indent: indent, hangingExtra: 0),
                                            range: listLineParagraphRange(block))
                }
            default:
                pendingItem = nil
            }
        }
    }

    /// Re-styles a footnote definition's indented continuation lines as footnote
    /// body rather than an indented code block. A `[^id]:` definition whose body
    /// continues on 4-space-indented lines parses those lines as `.indentedCodeBlock`
    /// (any 4-space indent is indented code); when such a block directly follows a
    /// footnote definition, drop its code panel and give it the metadata text style
    /// so it reads as part of the note.
    func restyleFootnoteContinuationLines(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        restrictedTo: NSRange?
    ) {
        var inFootnote = false
        for block in orderedBlocks {
            switch block.kind {
            case .footnoteDefinition:
                inFootnote = true
            case .blank:
                break // a single blank still allows a loose continuation
            case .indentedCodeBlock where inFootnote:
                let clamped = NSIntersectionRange(block.sourceRange, NSRange(location: 0, length: attributed.length))
                guard clamped.length > 0,
                      restrictedTo.map({ MarkdownRenderRange.intersects(clamped, $0) }) ?? true else { continue }
                attributed.removeAttribute(.hiMarkdownCodeBlock, range: clamped)
                attributed.addAttributes(metadataBlockAttributes(), range: clamped)
            default:
                inFootnote = false
            }
        }
    }

    /// Runs the block-style post-passes that must win over the main loop, in one
    /// call so `applyBlockStyles` stays a single statement: the fenced-code panel
    /// unification, paragraph-separator blank collapse, soft-wrapped paragraph
    /// tightening, list-item continuation indent, and footnote continuation
    /// restyle. Order is independent (each touches disjoint ranges or is
    /// idempotent) except that the footnote restyle must follow the main loop's
    /// indented-code styling, which it does.
    func applyBlockStylePostPasses(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        orderedBlocks: [MarkdownBlock],
        source: String,
        width: CGFloat,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) {
        unifyFencedCodeBlockDecoration(to: attributed, blocks: document.blocks, restrictedTo: restrictedTo)
        applyParagraphSeparatorBlankStyles(to: attributed, document: document, orderedBlocks: orderedBlocks,
                                           source: source, restrictedTo: restrictedTo, blockIndex: blockIndex,
                                           activeRanges: visibilityPolicy.activeRanges)
        tightenSoftWrappedParagraphSpacing(to: attributed, orderedBlocks: orderedBlocks, restrictedTo: restrictedTo, blockIndex: blockIndex)
        applyListItemContinuationIndent(to: attributed, orderedBlocks: orderedBlocks, source: source, restrictedTo: restrictedTo)
        restyleFootnoteContinuationLines(to: attributed, orderedBlocks: orderedBlocks, restrictedTo: restrictedTo)
        styleQuotedFencedCodeRuns(to: attributed, orderedBlocks: orderedBlocks, source: source, restrictedTo: restrictedTo)
        styleQuotedTableRuns(to: attributed, orderedBlocks: orderedBlocks, source: source, width: width, visibilityPolicy: visibilityPolicy, restrictedTo: restrictedTo)
    }

    /// `orderedBlocks` must be `document.blocks` in source order (location
    /// ascending). The neighbor probe walks this list to decide whether a blank
    /// line sits between two visible blocks, so it relies on source ordering;
    /// `applyBlockStyles` passes the pipeline's already-ordered reparse blocks to
    /// avoid re-sorting the whole document on every render.
    func applyParagraphSeparatorBlankStyles(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        orderedBlocks: [MarkdownBlock],
        source: String,
        restrictedTo: NSRange?,
        blockIndex: MarkdownSourceRangeIndex? = nil,
        activeRanges: [NSRange] = []
    ) {
        let sourceLength = (source as NSString).length
        let candidates = paragraphSeparatorBlankCandidates(
            in: orderedBlocks,
            source: source,
            sourceLength: sourceLength,
            restrictedTo: restrictedTo,
            blockIndex: blockIndex
        )
        guard !candidates.isEmpty else {
            return
        }

        let protectedRanges = paragraphSpacingProtectedRanges(in: orderedBlocks, restrictedTo: restrictedTo, blockIndex: blockIndex)
        let protectedIndex = MarkdownRangeOverlapIndex(protectedRanges)

        for candidate in candidates {
            // Return at the end of the rendered directory enters this
            // source line. Its editable geometry should match the body
            // line that the next keystroke will create.
            if candidate.index > 0, orderedBlocks[candidate.index - 1].kind == .tableOfContents,
               activeRanges.contains(where: { $0.length == 0 && NSLocationInRange($0.location, candidate.range) }) {
                continue
            }
            guard !protectedIndex.intersects(candidate.range),
                  hasVisibleBlockNeighbor(in: orderedBlocks, from: candidate.index, direction: -1),
                  hasVisibleBlockNeighbor(in: orderedBlocks, from: candidate.index, direction: 1) else {
                continue
            }
            attributed.addAttributes(paragraphSeparatorBlankAttributes(), range: candidate.range)
        }
    }

    /// Removes the trailing paragraph gap from the soft-wrapped interior lines of
    /// a Markdown paragraph. Each source line is its own `.paragraph` block, and
    /// the body style's `paragraphSpacing` (the gap after a paragraph) is applied
    /// by AppKit after every newline — so a paragraph written across several
    /// source lines got a full paragraph gap between each of its own lines. A
    /// `.paragraph` line whose immediately following source block is another
    /// `.paragraph` line (no blank `.blank` block between them) is an interior
    /// line; only the paragraph's last line keeps the trailing gap.
    ///
    /// `orderedBlocks` is source-ordered, so block `index + 1` is the next source
    /// block. Self-contained per line (the decision reads only the next block), so
    /// full and partial renders agree; a window that clips a paragraph's last
    /// interior line merely leaves it at the full gap until the next full render.
    func tightenSoftWrappedParagraphSpacing(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        restrictedTo: NSRange?,
        blockIndex: MarkdownSourceRangeIndex? = nil
    ) {
        let tight = bodyParagraphStyle(paragraphSpacing: 0)
        let fullRange = NSRange(location: 0, length: attributed.length)
        let indices = restrictedTo.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? orderedBlocks.indices
        for index in indices {
            let block = orderedBlocks[index]
            guard block.kind == .paragraph else { continue }
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            guard index + 1 < orderedBlocks.count,
                  orderedBlocks[index + 1].kind == .paragraph else { continue }
            let range = NSIntersectionRange(block.sourceRange, fullRange)
            guard range.length > 0 else { continue }
            attributed.addAttribute(.paragraphStyle, value: tight, range: range)
        }
    }

    private func paragraphSeparatorBlankCandidates(
        in orderedBlocks: [MarkdownBlock],
        source: String,
        sourceLength: Int,
        restrictedTo: NSRange?,
        blockIndex: MarkdownSourceRangeIndex?
    ) -> [(index: Int, range: NSRange)] {
        var candidates: [(index: Int, range: NSRange)] = []
        // A blank block excludes its line break. Include the preceding two
        // UTF-16 units so a window starting inside CRLF still finds that blank.
        let candidateRange = restrictedTo.map { range in
            let start = max(0, range.location - 2)
            return NSRange(location: start, length: NSMaxRange(range) - start)
        }
        let indices = candidateRange.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? orderedBlocks.indices
        for index in indices where orderedBlocks[index].kind == .blank {
            let block = orderedBlocks[index]
            if let restrictedTo, block.sourceRange.location > NSMaxRange(restrictedTo) { break }
            // Only the FIRST blank line in a consecutive run is the paragraph
            // separator (collapsed so the gap comes from paragraph spacing). The
            // rest render as visible empty lines, so multiple blank lines the user
            // typed are shown instead of all collapsing into one invisible gap.
            if index > 0, orderedBlocks[index - 1].kind == .blank { continue }
            guard let blankRange = paragraphSeparatorBlankRange(for: block, source: source, sourceLength: sourceLength),
                  restrictedTo.map({ MarkdownRenderRange.intersects(blankRange, $0) }) ?? true else {
                continue
            }
            candidates.append((index, blankRange))
        }
        return candidates
    }

    private func paragraphSpacingProtectedRanges(
        in orderedBlocks: [MarkdownBlock], restrictedTo: NSRange?, blockIndex: MarkdownSourceRangeIndex?
    ) -> [NSRange] {
        var ranges: [NSRange] = []
        let indices = restrictedTo.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? orderedBlocks.indices
        for index in indices {
            let block = orderedBlocks[index]
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            switch block.kind {
            case .fencedCodeBlock, .mathBlock, .frontMatter, .htmlComment, .htmlBlock:
                ranges.append(block.sourceRange)
            default:
                break
            }
        }
        return ranges
    }

    private func paragraphSeparatorBlankRange(for block: MarkdownBlock, source: String, sourceLength: Int) -> NSRange? {
        let lineBreakLength = parser.lineBreakLength(after: block.sourceRange, in: source)
        let length = block.sourceRange.length + lineBreakLength
        guard lineBreakLength > 0 else { return nil }
        let range = NSRange(location: block.sourceRange.location, length: length)
        guard NSMaxRange(range) <= sourceLength else { return nil }
        return range
    }

    private func hasVisibleBlockNeighbor(in blocks: [MarkdownBlock], from index: Int, direction: Int) -> Bool {
        var probe = index + direction
        while blocks.indices.contains(probe) {
            let block = blocks[probe]
            switch block.kind {
            case .blank:
                probe += direction
                continue
            case .fencedCodeDelimiter, .mathBlockDelimiter:
                probe += direction
                continue
            default:
                return isVisibleParagraphSpacingNeighbor(block.kind)
            }
        }
        // The editable empty paragraph at EOF follows a trailing separator
        // even before its first character produces a visible block.
        return direction > 0
    }

    private func isVisibleParagraphSpacingNeighbor(_ kind: MarkdownBlock.Kind) -> Bool {
        switch kind {
        case .frontMatter, .htmlComment, .referenceDefinition:
            return false
        case .fencedCodeDelimiter, .mathBlockDelimiter:
            return false
        // A raw HTML block (rich `<details>`/`<figure>` or plain dim source) reads
        // as a visible block, so a blank line adjacent to one collapses to
        // paragraph spacing instead of staying a full-height empty line. The
        // collapse styles only the `.blank` block's own range; the HTML block's
        // range stays in `paragraphSpacingProtectedRanges`, so its own trailing
        // spacing is never double-counted.
        case .htmlBlock:
            return true
        default:
            return true
        }
    }

    private func paragraphSeparatorBlankAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 0
        paragraph.minimumLineHeight = 0.01
        paragraph.maximumLineHeight = 0.01
        paragraph.paragraphSpacing = 0
        paragraph.paragraphSpacingBefore = 0

        return [
            .font: PlatformFont.systemFont(ofSize: MarkdownAttributeRenderer.concealedMarkupFontSize),
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownParagraphSeparatorBlank: true,
            .paragraphStyle: paragraph
        ]
    }
}
