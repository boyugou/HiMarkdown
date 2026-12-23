import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func applyBlockStyles(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        visibilityPolicy: MarkupVisibilityPolicy,
        source: String,
        width: CGFloat = 0,
        imageBaseURL: URL? = nil,
        restrictedTo: NSRange? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil,
        mermaidImageProvider: ((String) -> PlatformImage?)? = nil
    ) -> TableGridPlan {
        // Source-ordered blocks (pipeline reparse blocks, else ordered here)
        // for equation numbering and paragraph-separator neighbor probing.
        let orderedBlocks = sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        // Consecutive indented-code lines are separate blocks but one visual
        // panel; sharing one blockOriginID across all indented-code runs lets
        // the panel renderer merge them (it groups by id, not class identity).
        let indentedCodeBackground = codeBlockBackground(blockOriginID: -1)
        // Concealed tables render as a grid image: one carrier row holds the
        // attachment (see applyTableHeaderRow/applyTableSeparatorRow) and each
        // other row collapses itself (see applyTableRowConcealment).
        let tablePlan = tableGridPlan(
            blocks: orderedBlocks,
            source: source,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            width: width
        )
        tablePlan.applyPresentationMarkers(to: attributed)
        // Source ranges of math constructs the caret is inside.
        let activeMathRanges = activeMathRanges(in: orderedBlocks, visibilityPolicy: visibilityPolicy)
        var equationNumbers = MarkdownLazyEquationBlockNumbers(blocks: orderedBlocks)
        // Rendered preview per active construct, keyed by its start location.
        // Delimiter blocks can be visited before their owning `.mathBlock`
        // because parsed block groups are not source-ordered, so this must be
        // precomputed before the main styling pass.
        let mathPreviewByConstructStart = activeMathPreviewMap(
            blocks: orderedBlocks,
            source: source,
            activeRanges: activeMathRanges,
            width: width
        )
        let unclosedMathOpenerLocations = unclosedMathBlockOpenerLocations(in: orderedBlocks)
        // Source order, not the parser's: a block inside another one (a comment
        // in a callout) must be styled after it in full and partial renders
        // alike. A partial render also stops once blocks pass its range.
        let stylingIndices = restrictedTo.flatMap { sourceOrderedBlockIndex?.candidateIndices(touching: $0) }
            ?? orderedBlocks.indices
        let nsSource = source as NSString
        var listDepths = MarkdownListIndent.DepthResolver(source: nsSource)
        for index in stylingIndices {
            let block = orderedBlocks[index]
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            switch block.kind {
            case .heading(level: 1):
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 18,
                    paragraphSpacing: 16,
                    weight: .bold,
                    level: 1,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .heading(level: 2):
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 16,
                    paragraphSpacing: 12,
                    weight: .bold,
                    level: 2,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .heading(level: 3):
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 14,
                    paragraphSpacing: 10,
                    weight: .semibold,
                    level: 3,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .heading(level: 4):
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 12,
                    paragraphSpacing: 8,
                    weight: .semibold,
                    level: 4,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .heading(level: 5):
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 10,
                    paragraphSpacing: 6,
                    weight: .semibold,
                    level: 5,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .heading:
                // H6 and below: keep the heading color (smaller size + semibold
                // weight already distinguish it from body); dimming to secondary
                // made H6 read as a muted caption with less presence than the body.
                applyHeadingParagraphSpacing(
                    to: attributed,
                    block: block,
                    paragraphSpacingBefore: 8,
                    paragraphSpacing: 6,
                    weight: .semibold,
                    level: 6,
                    source: source,
                    visibilityPolicy: visibilityPolicy
                )
            case .quote:
                styleQuoteBlock(
                    in: attributed,
                    block: block,
                    source: source,
                    visibilityPolicy: visibilityPolicy,
                    orderedBlocks: orderedBlocks
                )
            case .unorderedListItem:
                // A bare marker (`-`/`*`/`+` with no following space) is not yet
                // a committed list item — the space is what commits it. Render it
                // as plain text so typing `-` shows a literal dash (and lets the
                // user continue to `---`, `-5`, etc.) until the space arrives.
                // CommonMark still treats a lone `-` as an empty item on export;
                // this is a live-editing affordance only.
                guard listMarkerIsCommitted(block, source: nsSource) else {
                    break
                }
                let depth = listDepths.depth(of: block.markupRange)
                // The paragraph style must span the whole line, not just the
                // content: TextKit takes a paragraph's indent from its first
                // character, which sits in the concealed marker prefix. Applied
                // only to contentRange, firstLineHeadIndent is ignored and
                // nested items never step in.
                attributed.addAttributes([
                    // Hang wrapped lines under the item text (past the bullet box)
                    // rather than back under the bullet itself.
                    .paragraphStyle: listParagraphStyle(
                        indent: listIndent(base: listBaseIndent, depth: depth),
                        hangingExtra: bulletBoxWidth
                    )
                ], range: listLineParagraphRange(block))
                // Frozen render: the bullet glyph always replaces the literal
                // `-`/`*`/`+` marker, even when the caret is on the line, so
                // editing a list item never flips it back to raw source.
                styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                applyBulletAttachment(to: attributed, block: block, source: source, resolvedDepth: depth)
                applyNestedHeadingStyle(
                    in: attributed, lineRange: block.sourceRange, innerStart: block.contentRange.location,
                    source: nsSource
                )
            case .orderedListItem:
                styleReadableBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                guard listMarkerIsCommitted(block, source: nsSource) else { break }
                attributed.addAttributes([
                    .paragraphStyle: orderedListParagraphStyle(
                        for: block,
                        source: source,
                        depth: listDepths.depth(of: block.markupRange)
                    )
                ], range: listLineParagraphRange(block))
                if let markup = block.markupRange {
                    applyOrderedListMarkerStyle(in: attributed, range: markup)
                }
                applyNestedHeadingStyle(
                    in: attributed, lineRange: block.sourceRange, innerStart: block.contentRange.location,
                    source: nsSource
                )
            case .taskListItem:
                guard let task = MarkdownTaskListMarker(in: nsSource, line: block.sourceRange) else { break }
                styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                let base = listIndent(base: listBaseIndent, depth: listDepths.depth(of: block.markupRange))
                applyTaskListStyle(
                    in: attributed,
                    task: task,
                    paragraphRange: listLineParagraphRange(block),
                    source: nsSource,
                    base: base
                )
            case .fencedCodeDelimiter:
                // Partial renders can install a diagram preview before styling its closing
                // fence. Restore that space after applying the normal fence style so full
                // and partial renders give the preview the same room.
                let reservedPreviewSpacing: CGFloat? = (attributed.attribute(
                    .hiMarkdownMathPreview,
                    at: block.sourceRange.location,
                    effectiveRange: nil
                ) != nil)
                    ? (attributed.attribute(
                        .paragraphStyle,
                        at: block.sourceRange.location,
                        effectiveRange: nil
                    ) as? NSParagraphStyle)?.paragraphSpacing
                    : nil
                var fenceAttributes = codeBlockAttributes()
                if block.startsWithinLine(of: nsSource) {
                    // The line of a list item keeps the item's paragraph style, and the panel
                    // starts below it.
                    fenceAttributes[.paragraphStyle] = nil
                    fenceAttributes[.hiMarkdownCodeBlock] = nil
                }
                fenceAttributes[.foregroundColor] = settings.palette.color(.secondaryText)
                attributed.addAttributes(fenceAttributes, range: block.sourceRange)
                // A fence that is being typed has no code body or language picker
                // to edit yet. Leave its marker and info string at code font size.
                let editingLoneOpener = visibilityPolicy.visibility(for: block) == .revealed
                    && document.blocks.contains { owner in
                        guard case .fencedCodeBlock = owner.kind else { return false }
                        return owner.sourceRange == block.sourceRange && owner.trailingMarkupRange == nil
                    }
                if !editingLoneOpener {
                    styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                }
                if let reservedPreviewSpacing {
                    let para = (attributed.attribute(
                        .paragraphStyle,
                        at: block.sourceRange.location,
                        effectiveRange: nil
                    ) as? NSParagraphStyle)
                        .flatMap { $0.mutableCopy() as? NSMutableParagraphStyle } ?? NSMutableParagraphStyle()
                    para.paragraphSpacing = reservedPreviewSpacing
                    attributed.addAttribute(.paragraphStyle, value: para, range: block.sourceRange)
                }
            case .fencedCodeBlock(let language):
                // `mermaid` / `math` fences render as a transparent block image (no
                // code panel; panel/fence styling for ordinary code runs in the
                // post-pass). Ordinary languages and not-yet-rendered images fall
                // through to code. Both are editable: the caret inside reveals the
                // source and a live preview below, re-freezing the image on exit.
                let editingDiagram = ["mermaid", "math"].contains(language?.lowercased() ?? "")
                    && visibilityPolicy.isRangeActive(block.sourceRange)
                if editingDiagram
                    || !applyFencedBlockImageIfNeeded(
                        to: attributed,
                        block: block,
                        language: language,
                        source: source,
                        width: width,
                        mermaidImageProvider: mermaidImageProvider
                    ) {
                    let blockBackground = codeBlockBackground(
                        blockOriginID: block.sourceRange.location,
                        language: language
                    )
                    // The last code row owns its line ending for layout. In an
                    // empty row that newline is its only glyph and carries both
                    // the insertion indent and its gutter number.
                    var bodyRows = block.contentRange
                    bodyRows.length += parser.lineBreakLength(after: bodyRows, in: source)
                    attributed.addAttributes(
                        codeBlockAttributes(isBody: true, background: blockBackground),
                        range: bodyRows
                    )
                    applySyntaxHighlighting(
                        to: attributed,
                        contentRange: block.contentRange,
                        language: language,
                        source: source
                    )
                    applyCodeLineNumberAttributes(
                        to: attributed,
                        range: bodyRows,
                        source: source as NSString,
                        language: language
                    )
                    if editingDiagram {
                        applyActiveFencedDiagramPreview(
                            to: attributed,
                            block: block,
                            language: language?.lowercased(),
                            source: source,
                            width: width,
                            mermaidImageProvider: mermaidImageProvider
                        )
                    }
                }
            case .mathBlockDelimiter:
                applyMathBlockDelimiterStyle(
                    to: attributed,
                    block: block,
                    visibilityPolicy: visibilityPolicy,
                    activeMathRanges: activeMathRanges,
                    mathPreviewByConstructStart: mathPreviewByConstructStart,
                    isUnclosedOpener: unclosedMathOpenerLocations.contains(block.sourceRange.location)
                )
            case .mathBlock:
                applyMathBlockStyle(
                    to: attributed,
                    block: block,
                    source: source,
                    visibilityPolicy: visibilityPolicy,
                    preview: mathPreviewByConstructStart[block.sourceRange.location],
                    equationNumber: equationNumbers.number(for: block),
                    width: width
                )
            case .indentedCodeBlock:
                // Style the WHOLE line (including the leading 4-space / tab
                // indent), not just contentRange: TextKit reads a line's
                // paragraph style from its first glyph, so styling only the
                // post-indent content left the line at the default headIndent and
                // collapsed the panel's left inset. Indented code reserves no
                // line-number gutter (isBody: false) and emits no line numbers —
                // each indented line is its own block, so a per-block counter
                // can't number a run 1..n across partial renders, and a
                // reserved-but-unnumbered gutter overlapped the code. Fenced code
                // is the line-numbered path.
                attributed.addAttributes(
                    codeBlockAttributes(isBody: false, background: indentedCodeBackground),
                    range: block.sourceRange
                )
            case .thematicBreak:
                applyThematicBreakStyle(to: attributed, block: block, visibilityPolicy: visibilityPolicy)
            case .frontMatter:
                // A subtle rounded card sets the document's metadata apart from the
                // body: key/value lines inset from the card edges, `---`/`+++`
                // delimiters concealed. See styleFrontMatterCard.
                styleFrontMatterCard(to: attributed, block: block, source: source)
            case .htmlComment:
                // Show the whole comment (delimiters included) as de-emphasized
                // monospace, so it reads unmistakably as a comment and stays
                // editable, rather than concealing `<!--`/`-->` and leaving the
                // body looking like ordinary dimmed prose.
                attributed.addAttributes(metadataBlockAttributes(), range: block.sourceRange)
            case .htmlBlock:
                if applyStructuralHTMLBlockIfNeeded(to: attributed, block: block, source: source) {
                    break
                }
                if !applyHTMLImageBlockIfNeeded(
                    to: attributed,
                    block: block,
                    source: source,
                    width: width,
                    imageBaseURL: imageBaseURL,
                    visibilityPolicy: visibilityPolicy
                ) {
                    attributed.addAttributes(metadataBlockAttributes(), range: block.sourceRange)
                }
            case .referenceDefinition:
                attributed.addAttributes(metadataBlockAttributes(), range: block.sourceRange)
            case .tableOfContents:
                applyTableOfContents(to: attributed, block: block, document: document, width: width)
            case .tableHeaderRow:
                applyTableHeaderRow(to: attributed, block: block, source: source, plan: tablePlan)
            case .tableSeparatorRow:
                applyTableSeparatorRow(to: attributed, block: block, plan: tablePlan)
            case .tableDataRow:
                applyTableDataRow(to: attributed, block: block, source: source, plan: tablePlan)
            case .alert(let alertKind):
                styleAlertBlock(
                    in: attributed, block: block, source: nsSource, kind: alertKind,
                    markerVisibility: visibilityPolicy.markupVisibility(for: block), restrictedTo: restrictedTo
                )
            case .footnoteDefinition:
                attributed.addAttributes(metadataBlockAttributes(), range: block.sourceRange)
                // Readable label, like ordered-list numbers: the `[^1]:`
                // marker is the only thing identifying which note a stacked
                // definition belongs to, so concealing it left a wall of
                // indistinguishable note bodies.
                styleReadableBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
            case .definitionTerm:
                attributed.addAttributes([
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .semibold),
                    .foregroundColor: settings.palette.color(.text)
                ], range: block.contentRange)
            case .definitionDescription:
                // Span the whole line (marker + content) so firstLineHeadIndent
                // governs the paragraph; on contentRange alone TextKit reads the
                // indent from the line's first glyph (the `:` marker) and ignores
                // it, leaving the description flush instead of indented.
                attributed.addAttributes([
                    .paragraphStyle: listParagraphStyle(indent: listBaseIndent)
                ], range: listLineParagraphRange(block))
                // Conceal the leading `:` marker in the rendered view (it reveals
                // on caret entry like other block markup), so a definition reads as
                // a clean indented description rather than a literal `: text` line.
                styleBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
            case .paragraph, .blank:
                break
            }
        }

        // Post-passes that must win over the main loop (panel unification, blank
        // collapse, paragraph tightening, list/footnote continuations).
        applyBlockStylePostPasses(
            to: attributed,
            document: document,
            orderedBlocks: orderedBlocks,
            source: source,
            width: width,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            blockIndex: sourceOrderedBlockIndex
        )
        return tablePlan
    }
}
