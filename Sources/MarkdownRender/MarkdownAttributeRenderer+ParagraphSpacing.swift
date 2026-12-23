import MarkdownCore
import PlatformKit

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
    /// Aligns a list continuation with its item's text. An indented empty
    /// line after a hard break uses the same geometry as a continuation that
    /// already has text. Return those line starts to the separator pass.
    private func applyListItemContinuationIndent(
        to attributed: NSMutableAttributedString,
        orderedBlocks: [MarkdownBlock],
        spans: [MarkdownSpan],
        source: String,
        restrictedTo: NSRange?
    ) -> Set<Int> {
        let ns = source as NSString
        var listDepths = MarkdownListIndent.DepthResolver(source: ns)
        var hardBreakEnds: Set<Int>?
        var pendingItem: MarkdownBlock?
        var preservedBlanks: Set<Int> = []
        let lastCandidateStart = restrictedTo.map { range in
            // The following source line can determine the spacing of the
            // last line in the render window.
            let lastCharacter = min(ns.length, max(range.location, NSMaxRange(range) - 1))
            return NSMaxRange(ns.lineRange(for: NSRange(location: lastCharacter, length: 0)))
        }
        for (index, block) in orderedBlocks.enumerated() {
            if let lastCandidateStart, block.sourceRange.location > lastCandidateStart { break }
            switch block.kind {
            case .unorderedListItem, .orderedListItem:
                pendingItem = listMarkerIsCommitted(block, source: ns) ? block : nil
            case .taskListItem:
                pendingItem = block
            case .blank, .paragraph:
                let line = block.sourceRange
                guard let item = pendingItem, let marker = item.markupRange else { continue }
                let first = line.length > 0 ? ns.character(at: line.location) : 0
                guard first == 0x20 || first == 0x09 else {
                    if block.kind == .paragraph { pendingItem = nil }
                    continue
                }
                if let restrictedTo, NSMaxRange(line) + 2 < restrictedTo.location { continue }
                let indent = MarkdownListMarkerGeometry.leadingIndent(in: ns, line: line)
                let list = MarkdownListMarkerGeometry(in: ns, line: item.sourceRange)
                let fullLine = ns.lineRange(for: line)
                let rendersLine = restrictedTo.map { MarkdownRenderRange.intersects(fullLine, $0) } ?? true
                var followsHardBreak = false
                if indent.column >= (list?.contentColumn ?? marker.length), index > 0 {
                    let previous = orderedBlocks[index - 1]
                    let preceding = previous.sourceRange
                    let end = NSMaxRange(preceding)
                    if (previous == item || previous.kind == .paragraph),
                       preceding.length > 0,
                       MarkdownRenderRange.canEndHardBreak(ns.character(at: end - 1)),
                       end + parser.lineBreakLength(after: preceding, in: source) == line.location {
                        let precedingLine = ns.lineRange(for: preceding)
                        let rendersPreceding = restrictedTo
                            .map { MarkdownRenderRange.intersects(precedingLine, $0) } ?? true
                        if rendersLine || rendersPreceding {
                            if hardBreakEnds == nil {
                                hardBreakEnds = Set(
                                    spans.lazy.filter { $0.kind == .hardLineBreak }
                                        .map { NSMaxRange($0.sourceRange) }
                                )
                            }
                            followsHardBreak = hardBreakEnds?.contains(end) == true
                            if followsHardBreak, rendersPreceding {
                                removeListItemGap(in: attributed, line: precedingLine)
                            }
                        }
                    }
                }
                guard rendersLine, block.kind == .paragraph || followsHardBreak else { continue }

                let base = listIndent(base: listBaseIndent, depth: listDepths.depth(of: marker))
                let isOrderedTask: Bool
                if case .taskListItem(_, isOrdered: true) = item.kind { isOrderedTask = true }
                else { isOrderedTask = false }
                if followsHardBreak || isOrderedTask && indent.column >= (list?.contentColumn ?? marker.length) {
                    let contentIndent = base + listContentMarkerWidth(for: item.kind)
                    let prefix = ns.substring(with: NSRange(location: line.location, length: indent.length)) as NSString
                    let body = bodyFont(ofSize: CGFloat(settings.bodyFontSize))
                    let indentWidth = min(contentIndent, prefix.size(withAttributes: [.font: body]).width)
                    // The prefix remains real Markdown whitespace and retains
                    // a normal font for the native caret. Include its width in
                    // the indent so it does not push the first typed glyph.
                    attributed.addAttribute(.paragraphStyle, value: listParagraphStyle(
                        indent: contentIndent - indentWidth, hangingExtra: indentWidth
                    ), range: fullLine)
                    if block.kind == .blank { preservedBlanks.insert(line.location) }
                } else {
                    attributed.addAttribute(
                        .paragraphStyle,
                        value: listParagraphStyle(indent: base + bulletBoxWidth),
                        range: listLineParagraphRange(block)
                    )
                }
            case .fencedCodeBlock, .fencedCodeDelimiter:
                // Text below code can still belong to the item, unless the code starts at the margin.
                let first = ns.character(at: block.sourceRange.location)
                if first != 0x20, first != 0x09, !block.startsWithinLine(of: ns) { pendingItem = nil }
            default:
                pendingItem = nil
            }
        }
        return preservedBlanks
    }

    private func removeListItemGap(in attributed: NSMutableAttributedString, line: NSRange) {
        guard let style = attributed.attribute(
                  .paragraphStyle,
                  at: line.location,
                  effectiveRange: nil
              ) as? NSParagraphStyle,
              let paragraph = style.mutableCopy() as? NSMutableParagraphStyle else { return }
        paragraph.paragraphSpacing = 0
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: line)
    }

    private func listContentMarkerWidth(for kind: MarkdownBlock.Kind) -> CGFloat {
        switch kind {
        case .orderedListItem: return orderedMarkerColumnWidth()
        case .taskListItem(_, let isOrdered): return checkboxBoxWidth + (isOrdered ? orderedMarkerColumnWidth() : 0)
        default: return bulletBoxWidth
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
    /// restyle. Lay out continuations before collapsing separators so an
    /// editable blank continuation is never treated as paragraph spacing.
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
        unifyFencedCodeBlockDecoration(
            to: attributed, blocks: document.blocks, source: source as NSString, restrictedTo: restrictedTo
        )
        tightenSoftWrappedParagraphSpacing(
            to: attributed,
            orderedBlocks: orderedBlocks,
            restrictedTo: restrictedTo,
            blockIndex: blockIndex
        )
        let editableListBlanks = applyListItemContinuationIndent(
            to: attributed, orderedBlocks: orderedBlocks, spans: document.spans, source: source,
            restrictedTo: restrictedTo
        )
        applyParagraphSeparatorBlankStyles(
            to: attributed,
            document: document,
            orderedBlocks: orderedBlocks,
            source: source,
            restrictedTo: restrictedTo,
            blockIndex: blockIndex,
            preserving: editableListBlanks,
            activeRanges: visibilityPolicy.activeRanges
        )
        restyleFootnoteContinuationLines(to: attributed, orderedBlocks: orderedBlocks, restrictedTo: restrictedTo)
        styleQuotedFencedCodeRuns(
            to: attributed,
            orderedBlocks: orderedBlocks,
            source: source,
            restrictedTo: restrictedTo
        )
        styleQuotedTableRuns(
            to: attributed,
            orderedBlocks: orderedBlocks,
            source: source,
            width: width,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo
        )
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
        preserving editableListBlanks: Set<Int> = [],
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

        let protectedRanges = paragraphSpacingProtectedRanges(
            in: orderedBlocks,
            restrictedTo: restrictedTo,
            blockIndex: blockIndex
        )
        let protectedIndex = MarkdownRangeOverlapIndex(protectedRanges)

        for candidate in candidates {
            // A newly editable line below a generated directory uses body metrics.
            if candidate.index > 0, orderedBlocks[candidate.index - 1].kind == .tableOfContents,
               activeRanges.contains(where: { $0.length == 0 && NSLocationInRange($0.location, candidate.range) }) {
                continue
            }
            guard !editableListBlanks.contains(candidate.range.location),
                  !protectedIndex.intersects(candidate.range),
                  hasVisibleBlockNeighbor(in: orderedBlocks, from: candidate.index, direction: -1),
                  hasVisibleBlockNeighbor(in: orderedBlocks, from: candidate.index, direction: 1) else {
                continue
            }
            let height = separatorHeight(at: candidate.index, in: orderedBlocks)
            attributed.addAttributes(paragraphSeparatorBlankAttributes(height: height), range: candidate.range)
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

    /// Most blocks are set apart by their own spacing, and the blank line between
    /// them collapses. In two places the blank line holds the space. A gap in a
    /// table's last row would belong to that row, and a click in it would open the
    /// table. A callout's color reaches above its first line.
    private func separatorHeight(at index: Int, in blocks: [MarkdownBlock]) -> CGFloat {
        let collapsed: CGFloat = 0.01
        guard index > 0 else { return collapsed }
        // The end of the document is where the next paragraph will be typed.
        let next = index + 1 < blocks.count ? blocks[index + 1].kind : .paragraph
        var precedesCallout = false
        switch next {
        case .alert: precedesCallout = true
        case .paragraph, .unorderedListItem, .orderedListItem, .taskListItem, .quote: break
        default: return collapsed
        }
        let scale = CGFloat(settings.bodyFontSize) / 17.0
        switch blocks[index - 1].kind {
        case .tableHeaderRow, .tableSeparatorRow, .tableDataRow: return 12 * scale
        // A callout brings the space below it.
        case .alert: return collapsed
        default: return precedesCallout ? 8 * scale : collapsed
        }
    }

    private func paragraphSeparatorBlankAttributes(height: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 0
        paragraph.minimumLineHeight = height
        paragraph.maximumLineHeight = height
        paragraph.paragraphSpacing = 0
        paragraph.paragraphSpacingBefore = 0

        return [
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownParagraphSeparatorBlank: true,
            .paragraphStyle: paragraph
        ]
    }
}
