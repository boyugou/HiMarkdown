import MarkdownCore
import PlatformKit

/// Lays out quotes and callouts as text of their own: code in them gets its panel and colors, a
/// callout its padding, and neighbors the same distances as on the page.
///
/// This runs over whole quotes, because a line does not show whether it is code. It starts after
/// the styles inside the lines are in place.
extension MarkdownAttributeRenderer {
    func applyQuotedText(
        to attributed: NSMutableAttributedString,
        blocks: [MarkdownBlock],
        blockIndex: MarkdownSourceRangeIndex?,
        source: NSString,
        width: CGFloat,
        activeRanges: [NSRange],
        restrictedTo: NSRange?
    ) {
        let indices = restrictedTo.flatMap { blockIndex?.candidateIndices(touching: $0) } ?? blocks.indices
        var pass = QuotedTextPass(
            attributed: attributed, source: source, width: width, activeRanges: activeRanges,
            window: restrictedTo.map { source.lineRange(for: $0) }, renderer: self,
            lists: MarkdownListIndent.DepthResolver(source: source)
        )
        var index = indices.lowerBound
        while index < indices.upperBound {
            switch blocks[index].kind {
            case .quote:
                var first = index
                while first > 0, blocks[first - 1].kind == .quote { first -= 1 }
                while index < blocks.count, blocks[index].kind == .quote { index += 1 }
                let quote = blocks[first..<index]
                pass.layOut(
                    quote, isCallout: false, holdsCode: quote.contains { !$0.quotedCodeRanges.isEmpty }
                )
                continue
            case .alert:
                let rows = MarkdownQuotedCodeFence.alertBodyRows(in: blocks[index].sourceRange, source: source)
                pass.layOut(rows[...], isCallout: true, holdsCode: !blocks[index].quotedCodeRanges.isEmpty)
            default:
                break
            }
            index += 1
        }
    }
}

private struct QuotedTextPass {
    let attributed: NSMutableAttributedString
    let source: NSString
    let width: CGFloat
    let activeRanges: [NSRange]
    let window: NSRange?
    let renderer: MarkdownAttributeRenderer
    var lists: MarkdownListIndent.DepthResolver

    private var metrics: MarkdownPageMetrics { renderer.metrics }

    private struct Code {
        let rows: ClosedRange<Int>
        /// Nil for code that is indented instead of fenced.
        let fence: MarkdownQuotedCodeFence?
    }

    /// - Parameter holdsCode: Whether the parser has found code in it. Most quotes have none.
    mutating func layOut(_ blocks: ArraySlice<MarkdownBlock>, isCallout: Bool, holdsCode: Bool) {
        let whole = NSUnionRange(blocks[blocks.startIndex].sourceRange, blocks[blocks.endIndex - 1].sourceRange)
        guard isRendered(whole) else { return }
        let blocks = Array(blocks)
        let code = holdsCode ? self.code(in: blocks, isCallout: isCallout) : []
        let rows = MarkdownQuotedRow.rows(
            in: blocks[...], code: code.map(\.rows), isCallout: isCallout, source: source, renderer: renderer,
            lists: &lists
        )
        for piece in code
            where isRendered(NSUnionRange(rows[piece.rows.lowerBound].line, rows[piece.rows.upperBound].line)) {
            layOutCode(rows[piece.rows], fence: piece.fence, isCallout: isCallout)
        }
        for index in rows.indices where isRendered(rows[index].line) {
            applyPadding(to: rows, at: index, isCallout: isCallout)
            applyGap(to: rows, at: index)
        }
    }

    private func code(in blocks: [MarkdownBlock], isCallout: Bool) -> [Code] {
        let fenced = MarkdownQuotedCodeFence.closedFences(in: blocks, rows: blocks.indices, source: source)
            .map { Code(rows: $0.openingRow...$0.closingRow, fence: $0) }
        // The title of a callout is not a part of its text.
        let text = min(isCallout ? 1 : 0, blocks.count)..<blocks.count
        let indented = MarkdownQuotedIndentedCode.runs(in: blocks, rows: text, source: source)
            .map { Code(rows: $0, fence: nil) }
        return (fenced + indented).sorted { $0.rows.lowerBound < $1.rows.lowerBound }
    }

    private func isRendered(_ range: NSRange) -> Bool {
        window.map { NSIntersectionRange($0, range).length > 0 } ?? true
    }

    // MARK: - Distances

    /// The room between the text of a callout and its edge.
    private func applyPadding(to rows: [MarkdownQuotedRow], at index: Int, isCallout: Bool) {
        let row = rows[index]
        let top = metrics.calloutPadding - metrics.textRise
        let bottom = calloutBottomPadding
        if isCallout {
            attributed.addParagraphSpace(
                before: index == rows.startIndex ? top : 0, after: index == rows.endIndex - 1 ? bottom : 0,
                in: row.line
            )
        }
        if let alert = row.nestedAlert {
            attributed.addParagraphSpace(
                before: row.line.location == alert.start ? top : 0,
                after: endsNestedCallout(rows, at: index) ? bottom : 0, in: row.line
            )
        }
        if row.panel == nil || row.panel ?? 0 < 0 {
            // The lines of a callout of the first level have its padding already.
            attributed.insetParagraphs(
                leading: 0, trailing: row.nestedAlert == nil ? 0 : metrics.calloutTrailingPadding, in: row.line
            )
        }
    }

    private var calloutBottomPadding: CGFloat { metrics.calloutPadding + metrics.textRise }

    private func endsNestedCallout(_ rows: [MarkdownQuotedRow], at index: Int) -> Bool {
        guard let alert = rows[index].nestedAlert else { return false }
        return index == rows.endIndex - 1 || rows[index + 1].nestedAlert?.start != alert.start
    }

    private func trailingInset(of row: MarkdownQuotedRow, isCallout: Bool) -> CGFloat {
        CGFloat((isCallout ? 1 : 0) + (row.nestedAlert == nil ? 0 : 1)) * metrics.calloutTrailingPadding
    }

    private func applyGap(to rows: [MarkdownQuotedRow], at index: Int) {
        let row = rows[index]
        guard index > rows.startIndex else { return }
        // The empty line at the end of an inner quote belongs to it.
        let endsQuoteAbove = rows[index - 1].depth > row.depth
        guard let above = rows[index - 1].role ?? (endsQuoteAbove ? .text(inItem: false) : nil) else { return }
        let rhythm = MarkdownPageRhythm(metrics: metrics)
        guard let role = row.role else {
            // An empty line between two others is the gap between them. At the end of the quote,
            // or with the caret on it, it is the line where the next text will be typed.
            guard index + 1 < rows.endIndex, !holdsCaret(row.line) else { return }
            let below = rows[index + 1]
            var gap = rhythm.gap(from: above, to: below.role ?? .text(inItem: false), acrossEmptyLine: true)
            if below.depth != rows[index - 1].depth { gap = max(gap, metrics.paragraphGap) }
            // The last line of an inner quote only ends it. The gap stands in front of the next line.
            if below.depth < row.depth { gap = 0 }
            attributed.removeAttribute(.kern, range: row.line)
            attributed.removeAttribute(.hiMarkdownQuoteMetricsCarrier, range: row.line)
            attributed.addAttributes(renderer.emptyLineAttributes(height: gap), range: row.line)
            if endsNestedCallout(rows, at: index) {
                attributed.addParagraphSpace(before: 0, after: calloutBottomPadding, in: row.line)
            }
            return
        }
        guard row.panel == nil || row.panel != rows[index - 1].panel else { return }
        var gap = rhythm.gap(from: above, to: role, acrossEmptyLine: false)
        if row.depth != rows[index - 1].depth { gap = max(gap, metrics.paragraphGap) }
        attributed.addParagraphSpace(before: gap, in: row.line)
    }

    private func holdsCaret(_ line: NSRange) -> Bool {
        let end = source.contentsEnd(ofLineAt: line.location)
        return activeRanges.contains { $0.length == 0 && $0.location >= line.location && $0.location <= end }
    }

    // MARK: - Code

    private mutating func layOutCode(
        _ rows: ArraySlice<MarkdownQuotedRow>, fence: MarkdownQuotedCodeFence?, isCallout: Bool
    ) {
        guard let opening = rows.first, let closing = rows.last else { return }
        var leading = renderer.metrics.quoteTextIndent(
            ofLineAt: opening.line.location, depth: opening.depth, source: source, lists: &lists
        )
        let item = [0x20, 0x09].contains(source.character(at: opening.content.location))
            ? lists.enclosure(ofLineAt: opening.content.location, quoteDepth: opening.depth)
            : nil
        leading += renderer.metrics.contentIndent(in: item, source: source)
        let layout = MarkdownCodePanelLayout(
            leading: leading,
            trailing: trailingInset(of: opening, isCallout: isCallout),
            strippedColumns: fence == nil
                ? 4 + (item?.marker.contentColumn ?? 0)
                : MarkdownListMarkerGeometry.leadingIndent(in: source, line: opening.content).column,
            columnWidth: width
        )
        var styles = MarkdownCodeLineStyles(renderer: renderer, layout: layout)
        let panel = NSRange(location: opening.line.location, length: NSMaxRange(closing.line) - opening.line.location)
        attributed.addAttribute(
            .hiMarkdownCodeBlock,
            value: renderer.codeBlockBackground(
                blockOriginID: opening.line.location, language: fence?.language,
                leadingInset: layout.leading, trailingInset: layout.trailing
            ),
            // The line break after the panel is not a part of it.
            range: NSRange(location: panel.location, length: NSMaxRange(closing.content) - panel.location)
        )
        for row in rows where isRendered(row.line) {
            attributed.addAttribute(
                .paragraphStyle,
                value: styles.style(forLine: row.line, codeStart: row.content.location, in: source),
                range: row.line
            )
            let isFence = fence != nil
                && [opening.line.location, closing.line.location].contains(row.line.location)
            if isFence {
                let edge: MarkdownCodeFenceEdge = row.line.location == opening.line.location ? .opening : .closing
                attributed.addAttribute(.hiMarkdownCodeFenceEdge, value: edge, range: row.line)
            }
            attributed.addAttributes([
                .foregroundColor: isFence ? PlatformColor.clear : renderer.codeBlockForegroundColor(),
                .font: isFence ? MarkdownAttributeRenderer.concealedMarkupFont : renderer.codeBlockFont
            ], range: row.content)
            if !isFence,
               let prefix = styles.squeezedPrefix(ofLine: row.line, codeStart: row.content.location, in: source) {
                attributed.addAttribute(.kern, value: prefix.kern, range: prefix.range)
            }
        }
        attributed.addParagraphSpace(before: renderer.codeTopPadding, in: opening.line)
        attributed.addParagraphSpace(after: renderer.codeBottomPadding, in: closing.line)
        if let fence { applyColors(to: rows.dropFirst().dropLast(), language: fence.language) }
    }

    /// Reads the code without the markers of the quote, and colors it where it stands.
    private func applyColors(to rows: ArraySlice<MarkdownQuotedRow>, language: String?) {
        let code = rows.map { source.substring(with: $0.content) }.joined(separator: "\n")
        guard let tokens = SyntaxHighlightDispatcher.tokens(in: code, language: language) else { return }
        let theme = SyntaxTheme(codeBlockTheme: renderer.settings.codeBlockTheme, palette: renderer.settings.palette)
        var starts: [Int] = []
        var length = 0
        for row in rows {
            starts.append(length)
            length += row.content.length + 1
        }
        for token in tokens {
            // A token can span lines, as a comment does.
            var line = max(0, (starts.firstIndex { $0 > token.range.location } ?? starts.count) - 1)
            while line < starts.count, starts[line] < NSMaxRange(token.range) {
                let row = rows[rows.startIndex + line]
                let part = NSIntersectionRange(
                    token.range, NSRange(location: starts[line], length: row.content.length)
                )
                if part.length > 0, isRendered(row.line) {
                    attributed.addAttribute(
                        .foregroundColor, value: theme.color(for: token.kind),
                        range: NSRange(
                            location: row.content.location + part.location - starts[line], length: part.length
                        )
                    )
                }
                line += 1
            }
        }
    }
}
