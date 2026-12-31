import MarkdownCore
import PlatformKit

/// Styles the lines of quotes and callouts. The parser sees one block for each line of a quote and
/// one for a whole callout, so what a line holds, such as a heading or a list item, is found here.
public extension MarkdownAttributeRenderer {
    /// Styles one line of a quote. The text keeps the color of the page: the bar marks the quote.
    /// The markers stay hidden while the caret is in the quote, and a caret keeps out of them,
    /// because typing there would silently produce `x> quote`.
    internal func styleQuoteBlock(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy,
        orderedBlocks: [MarkdownBlock],
        lists: inout MarkdownListIndent.DepthResolver
    ) {
        let ns = source as NSString
        let markers = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: ns)
        guard !visibilityPolicy.showsUncommittedQuoteMarker(
            block,
            marker: markers,
            in: ns,
            orderedBlocks: orderedBlocks
        ) else { return }
        styleQuotedLine(
            in: attributed, line: block.sourceRange, markers: markers, holdsCode: !block.quotedCodeRanges.isEmpty,
            source: ns, visibilityPolicy: visibilityPolicy, lists: &lists
        )
    }

    /// - Parameter line: The line without its line break.
    internal func styleQuotedLine(
        in attributed: NSMutableAttributedString,
        line: NSRange,
        markers: MarkdownBlockquote.MarkerRun,
        holdsCode: Bool,
        source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy,
        lists: inout MarkdownListIndent.DepthResolver
    ) {
        guard markers.depth > 0, NSMaxRange(line) <= attributed.length else { return }
        attributed.addAttributes([
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownFrozenBlockMarkup: true
        ], range: markers.range)
        let content = NSRange(
            location: NSMaxRange(markers.range), length: max(0, NSMaxRange(line) - NSMaxRange(markers.range))
        )
        if content.length == 0 {
            preserveEmptyQuoteMetrics(in: attributed, marker: markers, source: source)
        } else if !holdsCode {
            applyNestedHeadingStyle(in: attributed, content: content, source: source)
            applyQuotedListStyle(
                in: attributed, line: line, content: content, depth: markers.depth,
                source: source, visibilityPolicy: visibilityPolicy, lists: &lists
            )
            applyQuotedAlertStyle(
                in: attributed, content: content, source: source, visibilityPolicy: visibilityPolicy
            )
        }
        attributed.insetParagraphs(
            leading: metrics.quoteTextIndent(
                ofLineAt: line.location,
                depth: markers.depth,
                source: source,
                lists: &lists
            ),
            in: line
        )
    }

    /// A heading in a quote or behind a list marker. The title takes the font and color of a
    /// heading, and its `###` is hidden. The line keeps the indent of the quote or the item.
    internal func applyNestedHeadingStyle(
        in attributed: NSMutableAttributedString, content: NSRange, source: NSString
    ) {
        // Most lines hold none, so do not copy their text.
        var start = content.location
        while start < NSMaxRange(content), source.character(at: start) == 0x20 { start += 1 }
        guard start < NSMaxRange(content), source.character(at: start) == 0x23 else { return }
        let text = source.substring(with: content)
        guard let heading = parser.parseATXHeadingLine(text),
              case .heading(let level) = heading.kind, let markup = heading.markupRange else { return }
        let line = source.lineRange(for: content)
        markHeading(heading, in: attributed, line: line)
        guard heading.hasHeadingSize(in: text as NSString) else { return }

        func sourceRange(_ range: NSRange) -> NSRange {
            NSRange(location: content.location + range.location, length: range.length)
        }
        attributed.addAttributes([
            .font: headingFont(forLevel: level),
            .foregroundColor: settings.palette.color(heading.isEmptyHeading ? .secondaryText : .heading)
        ], range: heading.isEmptyHeading ? content : sourceRange(heading.contentRange))
        attributed.changeParagraphs(in: line) {
            $0.lineHeightMultiple = headingLineHeightMultiple
            $0.maximumLineHeight = 0
        }
        guard !heading.isEmptyHeading else { return }
        let leading = sourceRange(markup)
        styleMarkup(in: attributed, range: leading, visibility: .concealed)
        styleMarkup(in: attributed, range: heading.trailingMarkupRange.map(sourceRange), visibility: .concealed)
        attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: leading)
    }

    /// Lists have the same geometry in a quote as on the page.
    private func applyQuotedListStyle(
        in attributed: NSMutableAttributedString,
        line: NSRange,
        content: NSRange,
        depth quoteDepth: Int,
        source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy,
        lists: inout MarkdownListIndent.DepthResolver
    ) {
        guard let marker = MarkdownListMarkerGeometry(in: source, line: content) else {
            applyQuotedItemTextStyle(
                in: attributed, line: line, content: content, depth: quoteDepth, source: source, lists: &lists
            )
            return
        }
        guard marker.hasSeparatingWhitespace else { return }
        let textIndent = metrics.listTextIndent(depth: lists.depth(of: content, quoteDepth: quoteDepth))
        if let task = MarkdownTaskListMarker(in: source, line: content), !visibilityPolicy.isWritingCheckbox(task) {
            let hidden = task.list.numberRange == nil ? content.location : NSMaxRange(task.list.prefixRange)
            let markup = NSRange(location: content.location, length: task.contentRange.location - content.location)
            styleMarkup(
                in: attributed,
                range: NSRange(location: hidden, length: NSMaxRange(markup) - hidden),
                visibility: .concealed
            )
            attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: markup)
            applyTaskListStyle(
                in: attributed, task: task, paragraphRange: line, source: source, textIndent: textIndent
            )
        } else if marker.numberRange != nil {
            attributed.addAttribute(
                .paragraphStyle,
                value: orderedItemParagraphStyle(
                    textIndent: textIndent, marker: marker.prefixRange, source: source
                ),
                range: line
            )
            styleSubtleSourceMarkup(in: attributed, range: marker.prefixRange)
            applyOrderedListMarkerStyle(in: attributed, range: marker.prefixRange)
            applyNestedHeadingStyle(in: attributed, content: marker.text(in: content), source: source)
        } else {
            attributed.addAttribute(
                .paragraphStyle,
                value: indentedParagraphStyle(
                    textIndent: textIndent, markerWidth: metrics.bulletWidth,
                    prefix: hiddenPrefix(of: marker.prefixRange, source: source)
                ),
                range: line
            )
            styleMarkup(in: attributed, range: marker.prefixRange, visibility: .concealed)
            attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: marker.prefixRange)
            applyBulletAttachment(
                to: attributed,
                block: MarkdownBlock(
                    kind: .unorderedListItem, sourceRange: content, markupRange: marker.prefixRange,
                    contentRange: marker.text(in: content)
                ),
                source: source as String,
                resolvedDepth: lists.depth(of: content, quoteDepth: quoteDepth)
            )
            applyNestedHeadingStyle(in: attributed, content: marker.text(in: content), source: source)
        }
    }

    /// A further line of an item in a quote.
    private func applyQuotedItemTextStyle(
        in attributed: NSMutableAttributedString,
        line: NSRange,
        content: NSRange,
        depth quoteDepth: Int,
        source: NSString,
        lists: inout MarkdownListIndent.DepthResolver
    ) {
        guard let item = lists.enclosure(ofLineAt: content.location, quoteDepth: quoteDepth, continuesText: true)
        else { return }
        let prefix = MarkdownListMarkerGeometry.leadingIndent(in: source, line: content)
        attributed.addAttribute(
            .paragraphStyle,
            value: indentedParagraphStyle(
                textIndent: metrics.contentIndent(in: item, source: source),
                prefix: LeadingSpace(
                    in: source, range: NSRange(location: content.location, length: prefix.length),
                    font: bodyFont(ofSize: metrics.bodySize)
                )
            ),
            range: line
        )
    }

    /// Keep a body-height fragment on a marker-only line without making the
    /// concealed prefix take more horizontal space or modifying the source.
    internal func preserveEmptyQuoteMetrics(
        in attributed: NSMutableAttributedString,
        marker: MarkdownBlockquote.MarkerRun,
        source: NSString
    ) {
        let last = NSMaxRange(marker.range) - 1
        let index = source.character(at: last) == 0x20 ? last : marker.lastMarkerLocation
        let carrier = NSRange(location: index, length: 1)
        let character = source.substring(with: carrier) as NSString
        let font = bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        let width = character.size(withAttributes: [.font: font]).width
        let collapsedWidth = character.size(withAttributes: [.font: PlatformFont.systemFont(ofSize: 0.1)]).width
        attributed.addAttributes([
            .font: font, .kern: collapsedWidth - width, .hiMarkdownQuoteMetricsCarrier: true
        ], range: carrier)
    }

    /// Accents a nested alert's `[!KIND]` marker line written inside a blockquote
    /// (`> > [!WARNING]`) — which the alert parser only matches at one `>` level —
    /// so it reads as a callout header in the kind's accent color.
    private func applyQuotedAlertStyle(
        in attributed: NSMutableAttributedString,
        content: NSRange,
        source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        guard let (kind, marker) = MarkdownQuotedAlert.marker(in: content, source: source) else { return }
        styleAlertHeader(
            in: attributed,
            range: marker,
            source: source,
            kind: kind,
            visibility: visibilityPolicy.alertMarkerVisibility(in: marker)
        )
    }
}

private extension MarkdownListMarkerGeometry {
    /// What stands behind the marker in `line`.
    func text(in line: NSRange) -> NSRange {
        NSRange(location: contentLocation, length: max(0, NSMaxRange(line) - contentLocation))
    }
}
