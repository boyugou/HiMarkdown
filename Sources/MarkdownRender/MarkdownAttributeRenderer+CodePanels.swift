import MarkdownCore
import PlatformKit

/// Where a code panel stands in the text column, and the code in it.
struct MarkdownCodePanelLayout {
    /// From the edges of the column to the panel.
    let leading: CGFloat
    let trailing: CGFloat
    let padding: CGFloat
    var gutter: CGFloat
    /// How many columns of white space in front of a line are not code.
    let strippedColumns: Int
    let columnWidth: CGFloat

    init(
        metrics: MarkdownPageMetrics, leading: CGFloat, trailing: CGFloat = 0,
        gutter: CGFloat = 0, strippedColumns: Int
    ) {
        self.gutter = gutter
        self.strippedColumns = strippedColumns
        columnWidth = metrics.columnWidth
        guard columnWidth > 0 else {
            self.leading = leading
            self.trailing = trailing
            padding = metrics.codeInset
            return
        }

        // Fit the background and the code together. Moving only the text
        // can leave it outside the panel in a narrow list inside a quote.
        let room = columnWidth - metrics.minimumCodeWidth - gutter
        let minimumInset = gutter > 0 ? metrics.codeInset : min(metrics.codeInset, columnWidth * 0.08)
        let outside = max(0, room - 2 * minimumInset)
        self.trailing = min(trailing, outside / 2)
        self.leading = min(leading, outside - self.trailing)
        padding = min(metrics.codeInset, max(0, room - self.leading - self.trailing) / 2)
    }
}

extension MarkdownAttributeRenderer {
    /// Lays out the lines of code blocks and gives each block its panel. This runs after all blocks
    /// have their styles, because a fence and the code in it are different blocks.
    func applyCodePanels(
        to attributed: NSMutableAttributedString,
        blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex?,
        source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy,
        diagramProvider: ((String) -> DiagramPicture?)?,
        restrictedTo: NSRange?
    ) {
        let page = MarkdownPageReader(blocks: blocks, source: source, renderer: self)
        var lists = MarkdownListIndent.DepthResolver(source: source)
        // A block excludes the line break behind it, which has the style of its last line. Two units
        // before the window still find a block whose CRLF the window splits.
        let window = restrictedTo.map { NSRange(location: max(0, $0.location - 2), length: $0.length + 2) }
        let indices = window.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? blocks.indices
        for index in indices {
            let block = blocks[index]
            if let window, !MarkdownRenderRange.intersects(block.sourceRange, window) { continue }
            switch block.kind {
            case .fencedCodeBlock(let language):
                // A diagram or a formula stands on the page without a panel.
                if fencedBlockRendersAsBlockImage(in: attributed, contentRange: block.contentRange) {
                    attributed.removeAttribute(.hiMarkdownCodeBlock, range: block.sourceRange)
                    continue
                }
                applyFencedCodePanel(
                    to: attributed, block: block, language: language, source: source,
                    leading: itemIndent(of: block, source: source, lists: &lists),
                    visibilityPolicy: visibilityPolicy, restrictedTo: restrictedTo
                )
                if ["mermaid", "math"].contains(language?.lowercased() ?? ""),
                   visibilityPolicy.isRangeActive(block.sourceRange) {
                    applyActiveFencedDiagramPreview(
                        to: attributed, block: block, language: language?.lowercased(), source: source as String,
                        width: columnWidth, diagramProvider: diagramProvider
                    )
                }
            case .mathBlock:
                attributed.insetParagraphs(
                    leading: itemIndent(of: block, source: source, lists: &lists),
                    in: source.lineRange(for: block.sourceRange)
                )
                applyMathPanelPadding(to: attributed, block: block)
            case .indentedCodeBlock where page.isFootnoteText(index):
                attributed.removeAttribute(.hiMarkdownCodeBlock, range: block.sourceRange)
                applyFootnoteContinuationStyle(to: attributed, line: block, source: source)
            case .indentedCodeBlock:
                let first = blocks[page.firstLine(ofIndentedCodeAt: index)].sourceRange.location
                applyIndentedCodeLine(
                    to: attributed, line: block, item: lists.enclosure(ofLineAt: first), source: source
                )
                let line = source.lineRange(for: block.sourceRange)
                let neighbors = page.indentedCode(besideLineAt: index)
                attributed.addParagraphSpace(
                    before: neighbors.above ? 0 : codeTopPadding, after: neighbors.below ? 0 : codeBottomPadding,
                    in: line
                )
            case .blank where page.isInsideIndentedCode(index):
                let first = blocks[page.firstLine(ofIndentedCodeAt: index)].sourceRange.location
                applyIndentedCodeLine(
                    to: attributed, line: block, item: lists.enclosure(ofLineAt: first), source: source
                )
            default:
                continue
            }
        }
    }

    private func applyFencedCodePanel(
        to attributed: NSMutableAttributedString, block: MarkdownBlock, language: String?, source: NSString,
        leading: CGFloat, visibilityPolicy: MarkupVisibilityPolicy, restrictedTo: NSRange?
    ) {
        let opening = source.lineRange(for: NSRange(location: block.sourceRange.location, length: 0))
        var lines = source.lineRange(for: block.sourceRange)
        // A window can contain just the LF of a closing CRLF. The delimiter
        // has no attributes there yet. Resolve both edges from the enclosing
        // block, leaving a lone opener editable while it is being typed.
        let typingOpener = block.markupRange == block.sourceRange && visibilityPolicy
            .visibility(for: block) == .revealed
        if !visibilityPolicy.revealsSimpleBlockMarkupOnFocus, !typingOpener {
            attributed.addAttribute(.hiMarkdownCodeFenceEdge, value: MarkdownCodeFenceEdge.opening, range: opening)
            if let closing = block.trailingMarkupRange {
                attributed.addAttribute(
                    .hiMarkdownCodeFenceEdge, value: MarkdownCodeFenceEdge.closing,
                    range: source.lineRange(for: closing)
                )
            }
        }
        // Behind a list marker, the opening fence is on the line of the item, and the panel starts
        // below that line.
        let item = block.startsWithinLine(of: source) ? MarkdownListMarkerGeometry(in: source, line: opening) : nil
        if item != nil {
            lines = NSRange(location: NSMaxRange(opening), length: NSMaxRange(lines) - NSMaxRange(opening))
            guard lines.length > 0 else { return }
        }
        let layout = MarkdownCodePanelLayout(
            metrics: metrics, leading: leading,
            gutter: settings.showsCodeBlockLineNumbers ? codeLineNumberGutterWidth : 0,
            strippedColumns: item?.contentColumn
                ?? MarkdownListMarkerGeometry.leadingIndent(in: source, line: opening).column
        )
        var fence = layout
        fence.gutter = 0
        let closing = block.trailingMarkupRange?.location ?? NSNotFound
        var fenceStyles = MarkdownCodeLineStyles(renderer: self, layout: fence)
        var bodyStyles = MarkdownCodeLineStyles(renderer: self, layout: layout)
        let last = source.lineRange(for: NSRange(location: max(lines.location, NSMaxRange(lines) - 1), length: 0))
        var location = restrictedTo.map { max(lines.location, source.lineRange(for: $0).location) } ?? lines.location
        let end = restrictedTo.map { min(NSMaxRange(lines), NSMaxRange($0)) } ?? NSMaxRange(lines)
        while location < end || location == lines.location {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            guard line.length > 0 else { break }
            let isFence = line.location == opening.location || NSLocationInRange(closing, line)
            let style = isFence
                ? fenceStyles.style(forLine: line, codeStart: line.location, in: source)
                : bodyStyles.style(forLine: line, codeStart: line.location, in: source)
            attributed.addAttribute(.paragraphStyle, value: style, range: line)
            if !isFence, layout.strippedColumns > 0 {
                // A caret in the structural indentation would make typing
                // add a second copy of the spaces that keep the code in its item.
                let count = MarkdownListMarkerGeometry.leadingLength(
                    in: source, line: line, column: layout.strippedColumns
                )
                if count > 0 {
                    attributed.addAttribute(
                        .hiMarkdownFrozenBlockMarkup, value: true, range: NSRange(location: location, length: count)
                    )
                }
                if let prefix = bodyStyles.squeezedPrefix(ofLine: line, codeStart: line.location, in: source) {
                    attributed.addAttribute(.kern, value: prefix.kern, range: prefix.range)
                }
            }
            let top = codeTopPadding + (item == nil ? 0 : metrics.tightGap)
            attributed.addParagraphSpace(
                before: line.location == lines.location ? top : 0,
                after: line.location == last.location ? codeBottomPadding : 0,
                in: line
            )
            location = NSMaxRange(line)
        }
        attributed.addAttribute(
            .hiMarkdownCodeBlock,
            value: codeBlockBackground(
                blockOriginID: block.sourceRange.location, language: language, leadingInset: layout.leading
            ),
            range: NSRange(
                location: max(lines.location, block.sourceRange.location),
                length: NSMaxRange(block.sourceRange) - max(lines.location, block.sourceRange.location)
            )
        )
    }

    private func applyIndentedCodeLine(
        to attributed: NSMutableAttributedString, line block: MarkdownBlock,
        item: MarkdownListIndent.DepthResolver.Enclosure?, source: NSString
    ) {
        let line = source.lineRange(for: block.sourceRange)
        let layout = MarkdownCodePanelLayout(
            metrics: metrics, leading: metrics.contentIndent(in: item, source: source),
            strippedColumns: 4 + (item?.marker.contentColumn ?? 0)
        )
        var styles = MarkdownCodeLineStyles(renderer: self, layout: layout)
        attributed.addAttributes(codeBlockAttributes(), range: line)
        attributed.addAttributes([
            .paragraphStyle: styles.style(forLine: line, codeStart: line.location, in: source),
            .hiMarkdownCodeBlock: codeBlockBackground(
                blockOriginID: MarkdownCodeBlockBackground.indentedCodeID, leadingInset: layout.leading
            )
        ], range: line)
        if let prefix = styles.squeezedPrefix(ofLine: line, codeStart: line.location, in: source) {
            attributed.addAttribute(.kern, value: prefix.kern, range: prefix.range)
        }
    }

    /// The room between the edge of a panel and the first and last line of its code.
    var codeTopPadding: CGFloat { metrics.codePadding - metrics.textRise }
    var codeBottomPadding: CGFloat { metrics.codePadding + metrics.textRise }
}

/// The paragraph styles of the lines of one code block. A long line goes on two characters further
/// in than it starts, and breaks between words while it can.
struct MarkdownCodeLineStyles {
    private struct Key: Hashable {
        let stripped: Int
        let indent: Int
    }

    private let base: NSParagraphStyle
    private let layout: MarkdownCodePanelLayout
    private let textStart: CGFloat
    private let characterWidth: CGFloat
    private let tabWidth: Int
    private let deepestIndent: Int
    private var styles: [Key: NSParagraphStyle] = [:]

    init(renderer: MarkdownAttributeRenderer, layout: MarkdownCodePanelLayout) {
        let settings = renderer.settings
        self.layout = layout
        characterWidth = (" " as NSString).size(withAttributes: [.font: renderer.codeBlockFont]).width
        tabWidth = max(1, settings.codeBlockTabWidth)
        let textStart = layout.leading + layout.padding + layout.gutter
        self.textStart = textStart
        let trailing = layout.trailing + layout.padding
        let room = layout.columnWidth - textStart - trailing
        deepestIndent = layout.columnWidth > 0 ? max(0, Int(room / characterWidth) / 2) : .max
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.25
        paragraph.lineBreakMode = settings.wrapsCodeBlockLines ? .byWordWrapping : .byClipping
        paragraph.headIndent = textStart
        paragraph.firstLineHeadIndent = textStart
        paragraph.tailIndent = -trailing
        // Tabs count from the start of the code, not from the edge of the column.
        let interval = characterWidth * CGFloat(tabWidth)
        paragraph.tabStops = (0..<16).map { stop in
            NSTextTab(textAlignment: .left, location: textStart + CGFloat(stop) * interval)
        }
        paragraph.defaultTabInterval = interval
        base = paragraph
    }

    /// - Parameter codeStart: Where the code's line starts, after the markers of a quote.
    mutating func style(forLine line: NSRange, codeStart: Int, in source: NSString) -> NSParagraphStyle {
        let space = leadingSpace(ofLine: line, codeStart: codeStart, in: source)
        let key = Key(stripped: space.strippedSpaces, indent: min(space.codeColumns, deepestIndent))
        if let style = styles[key] { return style }
        guard let paragraph = base.mutableCopy() as? NSMutableParagraphStyle else { return base }
        paragraph.firstLineHeadIndent = max(0, textStart - CGFloat(key.stripped) * characterWidth)
        paragraph.headIndent = textStart + CGFloat(min(key.indent + 2, deepestIndent)) * characterWidth
        styles[key] = paragraph
        return paragraph
    }

    /// The white space that is not code stands to the left of the code. Where there is no room for
    /// all of it, this narrows it.
    func squeezedPrefix(ofLine line: NSRange, codeStart: Int, in source: NSString) -> (range: NSRange, kern: CGFloat)? {
        let stripped = leadingSpace(ofLine: line, codeStart: codeStart, in: source).strippedSpaces
        let excess = CGFloat(stripped) * characterWidth - textStart
        guard stripped > 0, excess > 0 else { return nil }
        return (NSRange(location: codeStart, length: stripped), -excess / CGFloat(stripped))
    }

    private func leadingSpace(
        ofLine line: NSRange, codeStart: Int, in source: NSString
    ) -> (strippedSpaces: Int, codeColumns: Int) {
        var location = codeStart
        var column = 0
        var strippedSpaces = 0
        while location < NSMaxRange(line) {
            switch source.character(at: location) {
            case 0x20:
                if column < layout.strippedColumns { strippedSpaces += 1 }
                column += 1
            case 0x09:
                column += tabWidth - column % tabWidth
            default:
                return (strippedSpaces, max(0, column - layout.strippedColumns))
            }
            location += 1
        }
        // An empty line keeps its caret at the start of the code.
        return (strippedSpaces, 0)
    }
}
