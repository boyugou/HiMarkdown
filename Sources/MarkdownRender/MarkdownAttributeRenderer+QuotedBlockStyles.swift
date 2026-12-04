import PlatformKit
import MarkdownCore

/// Renders single-line block constructs written inside a blockquote (`> ### Title`)
/// as that construct while keeping the quote's indent and bar. This is a
/// renderer-only treatment driven by the source `>` prefix, so it adds no parser
/// or incremental-reparse surface; multi-line quoted constructs (fenced code,
/// tables) are not handled here.
public extension MarkdownAttributeRenderer {
    /// Renders an ATX heading inside a blockquote: the title takes the heading
    /// font and color while keeping the quote's paragraph style (indent), and the
    /// `###` marker is concealed like a top-level heading's.
    func applyQuotedHeadingStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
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

    /// Renders a task-list item written inside a blockquote (`> - [x] task`):
    /// draws the checkbox glyph (reusing the top-level attachment over a synthetic
    /// task block scoped to the quote's inner content), conceals the `- ` bullet,
    /// and strikes through a completed item's text — keeping the quote indent.
    /// A nested item (extra leading whitespace before the marker, beyond the
    /// quote's own `> ` prefix) steps its indent in per level, same as a
    /// top-level nested list — see `applyQuotedListDepthIndent`.
    func applyQuotedTaskStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let inner = NSRange(location: innerStart, length: NSMaxRange(lineRange) - innerStart)
        guard inner.length > 2, NSMaxRange(inner) <= source.length else { return }
        let probe = MarkdownBlock(kind: .taskListItem(isCompleted: false), sourceRange: inner, markupRange: nil, contentRange: inner)
        guard let checkboxRange = taskCheckboxRange(in: probe, source: source as String),
              checkboxRange.location + 1 < source.length else { return }
        let mark = source.character(at: checkboxRange.location + 1)
        let isChecked = (mark == 0x78 || mark == 0x58) // x / X
        let block = MarkdownBlock(kind: .taskListItem(isCompleted: isChecked), sourceRange: inner, markupRange: nil, contentRange: inner)
        applyTaskCheckboxAttachment(in: attributed, block: block, source: source as String, isChecked: isChecked)

        // Conceal the leading `- ` bullet (the checkbox `[x]` is drawn as a glyph).
        var m = inner.location
        while m < checkboxRange.location, source.character(at: m) == 0x20 || source.character(at: m) == 0x09 { m += 1 }
        let markerRange = NSRange(location: m, length: checkboxRange.location - m)
        if markerRange.length > 0, NSMaxRange(markerRange) <= attributed.length {
            attributed.addAttributes([
                .font: PlatformFont.systemFont(ofSize: 0.1),
                .foregroundColor: PlatformColor.clear,
                .hiMarkdownFrozenBlockMarkup: true
            ], range: markerRange)
        }
        applyQuotedListDepthIndent(
            in: attributed, lineRange: lineRange, leadingWhitespaceColumns: m - inner.location, hangingExtra: checkboxBoxWidth
        )

        if isChecked {
            var c = NSMaxRange(checkboxRange)
            while c < NSMaxRange(inner), source.character(at: c) == 0x20 || source.character(at: c) == 0x09 { c += 1 }
            if c < NSMaxRange(inner) {
                attributed.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                                        range: NSRange(location: c, length: NSMaxRange(inner) - c))
            }
        }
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
        // Skip a task item `- [x]` / `- [ ]` (handled by applyQuotedTaskStyle).
        if afterMarker + 2 < lineEnd, source.character(at: afterMarker) == 0x5B {
            let m = source.character(at: afterMarker + 1)
            if (m == 0x20 || m == 0x78 || m == 0x58), source.character(at: afterMarker + 2) == 0x5D { return }
        }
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
        var i = innerStart
        while i < lineEnd, source.character(at: i) == 0x20 || source.character(at: i) == 0x09 { i += 1 }
        var digitsEnd = i
        while digitsEnd < lineEnd, source.character(at: digitsEnd) >= 0x30, source.character(at: digitsEnd) <= 0x39 { digitsEnd += 1 }
        guard digitsEnd > i, digitsEnd < lineEnd else { return }
        let separator = source.character(at: digitsEnd)
        guard separator == 0x2E || separator == 0x29 else { return } // . or )
        let afterSeparator = digitsEnd + 1
        let afterMarker: Int
        if afterSeparator == lineEnd {
            afterMarker = afterSeparator
        } else {
            guard source.character(at: afterSeparator) == 0x20 || source.character(at: afterSeparator) == 0x09 else { return }
            afterMarker = afterSeparator + 1
        }
        guard afterMarker <= lineEnd, NSMaxRange(lineRange) <= attributed.length else { return }
        // `markupRange` starts at `innerStart`, matching the unordered/task
        // cases: `orderedMarkerText`/`listDepth` both derive the marker text
        // and nesting depth from leading whitespace WITHIN `markupRange`.
        let block = MarkdownBlock(
            kind: .orderedListItem,
            sourceRange: NSRange(location: innerStart, length: lineEnd - innerStart),
            markupRange: NSRange(location: innerStart, length: afterMarker - innerStart),
            contentRange: NSRange(location: afterMarker, length: lineEnd - afterMarker)
        )
        let quoteBase = (attributed.attribute(.paragraphStyle, at: lineRange.location, effectiveRange: nil) as? NSParagraphStyle)?.headIndent ?? 0
        let depth = max(0, i - innerStart) / 2
        let base = quoteBase + MarkdownAttributeRenderer.listIndentStep * CGFloat(depth)
        let markerText = orderedMarkerText(for: block, source: source as String)
        attributed.addAttribute(
            .paragraphStyle,
            value: orderedListParagraphStyle(base: base, markerWidth: orderedMarkerWidth(markerText)),
            range: lineRange
        )
        let markerRange = NSRange(location: i, length: afterMarker - i)
        if markerRange.length > 0, NSMaxRange(markerRange) <= attributed.length {
            attributed.addAttribute(.font, value: orderedMarkerFont(), range: markerRange)
            attributed.addAttribute(.kern, value: orderedMarkerTrailingKern, range: NSRange(location: afterMarker - 1, length: 1))
        }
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
        let base = (attributed.attribute(.paragraphStyle, at: lineRange.location, effectiveRange: nil) as? NSParagraphStyle)?.headIndent ?? 0
        attributed.addAttribute(
            .paragraphStyle,
            value: listParagraphStyle(indent: MarkdownAttributeRenderer.listIndentStep * CGFloat(depth) + base, hangingExtra: hangingExtra),
            range: lineRange
        )
    }

    /// Accents a nested alert's `[!KIND]` marker line written inside a blockquote
    /// (`> > [!WARNING]`) — which the alert parser only matches at one `>` level —
    /// so it reads as a callout header in the kind's accent color. The body lines
    /// and any nested list are styled by the other quoted helpers.
    func applyQuotedAlertStyle(
        in attributed: NSMutableAttributedString,
        lineRange: NSRange,
        innerStart: Int,
        source: NSString
    ) {
        let lineEnd = NSMaxRange(lineRange)
        guard innerStart >= 0, innerStart < lineEnd, lineEnd <= source.length else { return }
        var i = innerStart
        while i < lineEnd, source.character(at: i) == 0x20 || source.character(at: i) == 0x09 { i += 1 }
        guard i + 2 < lineEnd, source.character(at: i) == 0x5B, source.character(at: i + 1) == 0x21 else { return } // [ !
        var j = i + 2
        while j < lineEnd, source.character(at: j) != 0x5D { j += 1 }
        guard j < lineEnd else { return }
        let kindText = source.substring(with: NSRange(location: i + 2, length: j - (i + 2)))
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard let kind = MarkdownBlock.AlertKind(rawValue: kindText) else { return }
        let accent = alertAccentColor(for: kind)
        // Render as a callout header "icon KIND", matching top-level alerts: the
        // icon replaces `[`, `!` and `]` conceal, and the KIND text is accented.
        let collapse: [NSAttributedString.Key: Any] = [
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: MarkdownAttributeRenderer.concealedMarkupFontSize)
        ]
        let iconFactory = MarkdownAlertIconAttachment(kind: kind, color: accent, pointSize: CGFloat(settings.bodyFontSize))
        if let iconImage = iconFactory.image {
            applyInlineImageGlyph(to: attributed, sourceRange: NSRange(location: i, length: 1),
                                  image: iconImage, drawSize: iconFactory.bounds.size, baselineOffset: iconFactory.bounds.origin.y)
        } else {
            attributed.addAttributes(collapse, range: NSRange(location: i, length: 1))
        }
        attributed.addAttributes(collapse, range: NSRange(location: i + 1, length: 1)) // `!`
        attributed.addAttributes(collapse, range: NSRange(location: j, length: 1))     // `]`
        let kindRange = NSRange(location: i + 2, length: j - (i + 2))
        if kindRange.length > 0 {
            attributed.addAttributes([
                .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .bold),
                .foregroundColor: accent
            ], range: kindRange)
        }
    }
}
