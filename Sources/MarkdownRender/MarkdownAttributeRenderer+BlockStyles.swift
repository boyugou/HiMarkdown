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
        var lists = MarkdownListIndent.DepthResolver(source: nsSource)
        for index in stylingIndices {
            let block = orderedBlocks[index]
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            // A block in a list item starts at the item's text and is that much narrower.
            let indent = isPlacedInItems(block.kind) ? itemIndent(of: block, source: nsSource, lists: &lists) : 0
            let width = width > 0 ? max(1, width - indent) : 0
            switch block.kind {
            case .heading(let level):
                applyHeadingStyle(
                    to: attributed, block: block, level: level, source: source, visibilityPolicy: visibilityPolicy
                )
            case .quote:
                styleQuoteBlock(
                    in: attributed,
                    block: block,
                    source: source,
                    visibilityPolicy: visibilityPolicy,
                    orderedBlocks: orderedBlocks,
                    lists: &lists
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
                let depth = lists.depth(of: block.markupRange)
                // The paragraph style must span the whole line, not just the
                // content: TextKit takes a paragraph's indent from its first
                // character, which sits in the concealed marker prefix.
                attributed.addAttribute(
                    .paragraphStyle,
                    value: indentedParagraphStyle(
                        textIndent: metrics.listTextIndent(depth: depth), markerWidth: metrics.bulletWidth,
                        prefix: hiddenPrefix(of: block.markupRange, source: nsSource)
                    ),
                    range: listLineParagraphRange(block)
                )
                // Frozen render: the bullet glyph always replaces the literal
                // `-`/`*`/`+` marker, even when the caret is on the line, so
                // editing a list item never flips it back to raw source.
                styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                applyBulletAttachment(to: attributed, block: block, source: source, resolvedDepth: depth)
                applyNestedHeadingStyle(in: attributed, content: block.contentRange, source: nsSource)
            case .orderedListItem:
                styleReadableBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                guard listMarkerIsCommitted(block, source: nsSource) else { break }
                if let markup = block.markupRange {
                    attributed.addAttribute(
                        .paragraphStyle,
                        value: orderedItemParagraphStyle(
                            textIndent: metrics.listTextIndent(depth: lists.depth(of: markup)),
                            marker: markup, source: nsSource
                        ),
                        range: listLineParagraphRange(block)
                    )
                    applyOrderedListMarkerStyle(in: attributed, range: markup)
                }
                applyNestedHeadingStyle(in: attributed, content: block.contentRange, source: nsSource)
            case .taskListItem:
                guard let task = MarkdownTaskListMarker(in: nsSource, line: block.sourceRange) else { break }
                styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
                applyTaskListStyle(
                    in: attributed,
                    task: task,
                    paragraphRange: listLineParagraphRange(block),
                    source: nsSource,
                    textIndent: metrics.listTextIndent(depth: lists.depth(of: block.markupRange))
                )
            case .fencedCodeDelimiter:
                attributed.addAttributes(codeBlockAttributes(), range: block.sourceRange)
                attributed.addAttributes([
                    .foregroundColor: settings.palette.color(.secondaryText)
                ], range: block.sourceRange)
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
            case .fencedCodeBlock(let language):
                // `mermaid` / `math` fences render as a transparent block image. Ordinary
                // languages and not-yet-rendered images are code, and `applyCodePanels` lays
                // it out. Both are editable: the caret inside reveals the source and a live
                // preview below, re-freezing the image on exit.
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
                    // The last code row owns its line ending for layout. In an
                    // empty row that newline is its only glyph and carries both
                    // the insertion indent and its gutter number.
                    var bodyRows = block.contentRange
                    bodyRows.length += parser.lineBreakLength(after: bodyRows, in: source)
                    attributed.addAttributes(codeBlockAttributes(), range: bodyRows)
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
                } else {
                    attributed.insetParagraphs(leading: indent, in: nsSource.lineRange(for: block.contentRange))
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
                    width: width,
                    leadingInset: indent
                )
            case .indentedCodeBlock:
                // Lines of indented code are separate blocks. `applyCodePanels` makes one panel of them.
                attributed.addAttributes(codeBlockAttributes(), range: block.sourceRange)
            case .thematicBreak:
                applyThematicBreakStyle(to: attributed, block: block)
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
                    visibilityPolicy: visibilityPolicy, lists: &lists, restrictedTo: restrictedTo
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
                attributed.addAttribute(
                    .paragraphStyle,
                    value: indentedParagraphStyle(textIndent: metrics.listLevelIndent),
                    range: listLineParagraphRange(block)
                )
                // Conceal the leading `:` marker in the rendered view (it reveals
                // on caret entry like other block markup), so a definition reads as
                // a clean indented description rather than a literal `: text` line.
                styleBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
            case .paragraph, .blank:
                break
            }
            if indent > 0, block.kind != .mathBlock, !block.kind.isFencedCode {
                attributed.insetParagraphs(leading: indent, in: nsSource.lineRange(for: block.sourceRange))
            }
        }

        applyItemParagraphStyles(
            to: attributed, blocks: orderedBlocks, blockIndex: sourceOrderedBlockIndex, spans: document.spans,
            source: nsSource, restrictedTo: restrictedTo
        )
        applyCodePanels(
            to: attributed, blocks: orderedBlocks, blockIndex: sourceOrderedBlockIndex, source: nsSource,
            width: width, visibilityPolicy: visibilityPolicy, mermaidImageProvider: mermaidImageProvider,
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
        return tablePlan
    }

    /// Whether the main loop moves a block of this kind to the text of the list item around it.
    /// Quotes, paragraphs and code have more than one start and do it themselves.
    private func isPlacedInItems(_ kind: MarkdownBlock.Kind) -> Bool {
        switch kind {
        case .heading, .fencedCodeBlock, .mathBlock, .htmlBlock, .htmlComment, .thematicBreak,
             .tableHeaderRow, .tableSeparatorRow, .tableDataRow, .referenceDefinition: true
        default: false
        }
    }
}

private extension MarkdownBlock.Kind {
    var isFencedCode: Bool {
        if case .fencedCodeBlock = self { return true }
        return false
    }
}
