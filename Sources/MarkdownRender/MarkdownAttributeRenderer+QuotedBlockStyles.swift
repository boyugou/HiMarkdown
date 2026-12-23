import MarkdownCore
import PlatformKit

/// Renders single-line block constructs written inside a blockquote (`> ### Title`)
/// as that construct while keeping the quote's indent and bar. This is a
/// renderer-only treatment driven by the source `>` prefix, so it adds no parser
/// or incremental-reparse surface; multi-line quoted constructs (fenced code,
/// tables) are not handled here.
public extension MarkdownAttributeRenderer {
    /// Renders an ATX heading inside a blockquote or behind a list marker: the title takes the
    /// heading font and color while keeping the paragraph style (indent) of the quote or the item,
    /// and the `###` marker is concealed like a top-level heading's.
    func applyNestedHeadingStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
        // Most lines have none, so do not copy their text.
        var start = innerStart
        while start < lineEnd, source.character(at: start) == 0x20 { start += 1 }
        guard start < lineEnd, source.character(at: start) == 0x23 else { return }
        let inner = NSRange(location: innerStart, length: lineEnd - innerStart)
        guard let heading = parser.parseATXHeadingLine(source.substring(with: inner)),
              case .heading(let level) = heading.kind, let markup = heading.markupRange else { return }
        attributed.addAttribute(.hiMarkdownATXHeadingHasTitle, value: !heading.isEmptyHeading, range: lineRange)
        guard !heading.isEmptyHeading else { return }

        func sourceRange(_ range: NSRange) -> NSRange {
            NSRange(location: innerStart + range.location, length: range.length)
        }
        let weight: PlatformFont.Weight = level <= 2 ? .bold : .semibold
        attributed.addAttributes([
            .font: bodyFont(ofSize: headingFontSize(forLevel: level), weight: weight),
            .foregroundColor: settings.palette.color(.heading)
        ], range: sourceRange(heading.contentRange))
        let leading = sourceRange(markup)
        styleMarkup(in: attributed, range: leading, visibility: .concealed)
        styleMarkup(in: attributed, range: heading.trailingMarkupRange.map(sourceRange), visibility: .concealed)
        attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: leading)
    }

    /// A quoted task uses the same checkbox and number columns as a
    /// top-level task, offset by the enclosing quote or callout.
    func applyQuotedTaskStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let end = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < end, end <= source.length, end <= attributed.length else { return }
        let inner = NSRange(location: innerStart, length: end - innerStart)
        guard let task = MarkdownTaskListMarker(in: source, line: inner) else { return }

        let quoteBase = (attributed.attribute(
            .paragraphStyle,
            at: lineRange.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent ?? 0
        let base = listIndent(base: quoteBase, depth: task.list.indent / 2)
        let concealedStart = task.list.numberRange == nil ? innerStart : NSMaxRange(task.list.prefixRange)
        let endOfMarkup = task.contentRange.location
        styleMarkup(
            in: attributed,
            range: NSRange(location: concealedStart, length: endOfMarkup - concealedStart),
            visibility: .concealed
        )
        attributed.addAttribute(
            .hiMarkdownFrozenBlockMarkup,
            value: true,
            range: NSRange(location: innerStart, length: endOfMarkup - innerStart)
        )
        applyTaskListStyle(in: attributed, task: task, paragraphRange: lineRange, source: source, base: base)
    }

    /// Renders an unordered-list item written inside a blockquote (`> - item`) with
    /// a bullet glyph in place of the `-`/`*`/`+` marker (reusing the top-level
    /// bullet attachment over a synthetic list block), keeping the quote indent. A
    /// task item (`- [x]`) is left to `applyQuotedTaskStyle`. A nested item steps
    /// its indent in per level — see `applyQuotedListDepthIndent`.
    func applyQuotedUnorderedListStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
        var i = innerStart
        while i < lineEnd, source.character(at: i) == 0x20 || source.character(at: i) == 0x09 { i += 1 }
        guard i + 1 < lineEnd else { return }
        let bullet = source.character(at: i)
        guard bullet == 0x2D || bullet == 0x2A || bullet == 0x2B,
              source.character(at: i + 1) == 0x20 || source.character(at: i + 1) == 0x09 else { return }
        let afterMarker = i + 2
        let inner = NSRange(location: innerStart, length: lineEnd - innerStart)
        guard MarkdownTaskListMarker(in: source, line: inner) == nil else { return }
        guard afterMarker <= lineEnd else { return }
        // `markupRange` starts at `innerStart` (not `i`), so it carries the
        // item's own leading whitespace: `blockMarkerRangeAndIndent`
        // (`applyBulletAttachment`'s depth lookup) and `listDepth` both derive
        // nesting depth by counting leading whitespace WITHIN `markupRange`
        // itself, the same convention a top-level list item's markupRange
        // (which starts at its line's true beginning) already uses. Starting
        // this one at the marker instead would always read depth 0, flattening
        // every nested item's bullet shape to a top-level disc.
        let block = MarkdownBlock(
            kind: .unorderedListItem,
            sourceRange: NSRange(location: innerStart, length: lineEnd - innerStart),
            markupRange: NSRange(location: innerStart, length: (i - innerStart) + 2),
            contentRange: NSRange(location: afterMarker, length: lineEnd - afterMarker)
        )
        applyBulletAttachment(to: attributed, block: block, source: source as String)
        applyQuotedListDepthIndent(
            in: attributed, lineRange: lineRange, leadingWhitespaceColumns: i - innerStart, hangingExtra: bulletBoxWidth
        )
        applyNestedHeadingStyle(in: attributed, lineRange: lineRange, innerStart: afterMarker, source: source)
    }

    /// Renders an ordered-list item written inside a blockquote (`> 1. item`):
    /// right-aligns the number in a fixed column with tabular figures, the
    /// same as a top-level ordered item, on top of the quote's own base
    /// indent — nesting steps in per level like the unordered/task cases.
    /// Unlike those, the depth-aware paragraph style always applies (even at
    /// depth 0), since an ordered item's right-aligned-number column layout
    /// is not simply "the quote's plain paragraph style, unchanged."
    func applyQuotedOrderedListStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
        let inner = NSRange(location: innerStart, length: lineEnd - innerStart)
        guard let marker = MarkdownListMarkerGeometry(in: source, line: inner),
              let numberRange = marker.numberRange, marker.hasSeparatingWhitespace,
              lineEnd <= attributed.length,
              MarkdownTaskListMarker(in: source, line: inner) == nil else { return }
        let quoteBase = (attributed.attribute(
            .paragraphStyle,
            at: lineRange.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent ?? 0
        let depth = marker.indent / 2
        let base = quoteBase + MarkdownAttributeRenderer.listIndentStep * CGFloat(depth)
        let markerText = source.substring(with: marker.prefixRange)
        attributed.addAttribute(
            .paragraphStyle,
            value: orderedListParagraphStyle(base: base, markerWidth: orderedMarkerWidth(markerText)),
            range: lineRange
        )
        let numberAndSeparator = NSRange(
            location: numberRange.location,
            length: NSMaxRange(marker.prefixRange) - numberRange.location
        )
        applyOrderedListMarkerStyle(in: attributed, range: numberAndSeparator)
        applyNestedHeadingStyle(
            in: attributed, lineRange: lineRange, innerStart: NSMaxRange(marker.prefixRange), source: source
        )
    }

    /// Steps a quoted list item's indent in per nesting level, on top of
    /// whatever base indent the enclosing quote/callout already applied
    /// (read back from the paragraph style already in effect at the line's
    /// start, so this works uniformly whether the caller is a plain
    /// blockquote's `quoteParagraphStyle(depth:)` or an alert callout's own
    /// callout-body paragraph style — no separate quote-depth parameter
    /// needed). A depth-0 item (flush with the quote's own indent, no
    /// leading whitespace before its marker beyond the `> ` prefix) is left
    /// alone: the base indent already positions it correctly, and skipping
    /// the no-op avoids replacing a paragraph style object for every
    /// non-nested quoted list item.
    private func applyQuotedListDepthIndent(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        leadingWhitespaceColumns: Int,
        hangingExtra: CGFloat
    ) {
        let depth = max(0, leadingWhitespaceColumns) / 2
        guard depth > 0, lineRange.location >= 0, lineRange.location < attributed.length else { return }
        let base = (attributed.attribute(
            .paragraphStyle,
            at: lineRange.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.headIndent ?? 0
        attributed.addAttribute(
            .paragraphStyle,
            value: listParagraphStyle(
                indent: MarkdownAttributeRenderer.listIndentStep * CGFloat(depth) + base,
                hangingExtra: hangingExtra
            ),
            range: lineRange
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
    /// so it reads as a callout header in the kind's accent color. The body lines
    /// and any nested list are styled by the other quoted helpers.
    func applyQuotedAlertStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
        var i = innerStart
        while i < lineEnd, source.character(at: i) == 0x20 || source.character(at: i) == 0x09 { i += 1 }
        guard i + 2 < lineEnd, source.character(at: i) == 0x5B,
              source.character(at: i + 1) == 0x21 else { return } // [ !
        var j = i + 2
        while j < lineEnd, source.character(at: j) != 0x5D { j += 1 }
        guard j < lineEnd else { return }
        let kindText = source.substring(with: NSRange(location: i + 2, length: j - (i + 2)))
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard let kind = MarkdownBlock.AlertKind(rawValue: kindText) else { return }
        let marker = NSRange(location: i, length: j - i + 1)
        styleAlertHeader(
            in: attributed,
            range: marker,
            source: source,
            kind: kind,
            visibility: visibilityPolicy.alertMarkerVisibility(in: marker)
        )
    }
}
