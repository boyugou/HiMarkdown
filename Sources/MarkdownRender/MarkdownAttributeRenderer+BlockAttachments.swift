import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Decorates a concealed alert callout: the accent bar plus a kind icon
    /// drawn over the `[` of `[!KIND]`, with the `!` and `]` brackets collapsed,
    /// so the title reads "icon KIND" (e.g. "ⓘ NOTE") in the accent color.
    func applyAlertConcealedDecoration(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        kind: MarkdownBlock.AlertKind,
        accent: PlatformColor
    ) {
        // The tinted rounded callout background AND the accent left bar are
        // painted by the text view from the cached block list (see
        // `drawBlockListAlertBackgrounds`), not from an attribute marker, so
        // it stays visible across the partial-render apply window.

        guard let markupRange = block.markupRange, markupRange.location != NSNotFound else { return }
        let ns = source as NSString
        guard NSMaxRange(markupRange) <= ns.length else { return }
        let marker = ns.substring(with: markupRange) as NSString
        let open = marker.range(of: "[!")
        guard open.location != NSNotFound else { return }
        let close = marker.range(of: "]", range: NSRange(location: NSMaxRange(open), length: marker.length - NSMaxRange(open)))
        guard close.location != NSNotFound else { return }

        let base = markupRange.location
        let collapse: [NSAttributedString.Key: Any] = [.foregroundColor: PlatformColor.clear, .font: PlatformFont.systemFont(ofSize: 0.1)]
        // Conceal the title row's leading `> ` (and any indent) so the callout
        // title reads "icon KIND" without a stray quote marker. `base + open`
        // is the `[`; everything from the line start up to it is the marker.
        if base + open.location > block.sourceRange.location {
            attributed.addAttributes(
                collapse,
                range: NSRange(location: block.sourceRange.location, length: base + open.location - block.sourceRange.location)
            )
        }
        let iconFactory = MarkdownAlertIconAttachment(kind: kind, color: accent, pointSize: CGFloat(settings.bodyFontSize))
        if let iconImage = iconFactory.image {
            applyInlineImageGlyph(
                to: attributed,
                sourceRange: NSRange(location: base + open.location, length: 1),
                image: iconImage,
                drawSize: iconFactory.bounds.size,
                baselineOffset: iconFactory.bounds.origin.y
            )
        }
        attributed.addAttributes(collapse, range: NSRange(location: base + open.location + 1, length: 1)) // `!`
        attributed.addAttributes(collapse, range: NSRange(location: base + close.location, length: 1))     // `]`

        // Conceal the `>` marker on each body line — the box + bar already mark
        // the callout, so leaving `> ` on every line is redundant clutter.
        concealAlertBodyQuoteMarkers(in: attributed, contentRange: block.contentRange, source: ns, collapse: collapse)
        applyAlertSeparatorMargin(in: attributed, block: block, source: ns)
    }

    /// A larger margin below the callout's last line. The tinted band
    /// (`alertBackgroundRect`) stops at the last line's text, excluding this
    /// margin, so consecutive callouts read as separate cards with a clear gap
    /// instead of one continuous tinted column.
    private func applyAlertSeparatorMargin(in attributed: NSMutableAttributedString, block: MarkdownBlock, source ns: NSString) {
        let probe = max(block.sourceRange.location, NSMaxRange(block.sourceRange) - 1)
        let clamped = NSIntersectionRange(ns.lineRange(for: NSRange(location: probe, length: 0)),
                                          NSRange(location: 0, length: attributed.length))
        guard clamped.length > 0,
              let para = (attributed.attribute(.paragraphStyle, at: clamped.location, effectiveRange: nil) as? NSParagraphStyle)?
                .mutableCopy() as? NSMutableParagraphStyle else { return }
        para.paragraphSpacing = max(para.paragraphSpacing, 16 * CGFloat(settings.bodyFontSize) / 17.0)
        attributed.addAttribute(.paragraphStyle, value: para, range: clamped)
    }

    private func concealAlertBodyQuoteMarkers(
        in attributed: NSMutableAttributedString,
        contentRange: NSRange,
        source ns: NSString,
        collapse: [NSAttributedString.Key: Any]
    ) {
        guard contentRange.location != NSNotFound, contentRange.length > 0,
              NSMaxRange(contentRange) <= ns.length else { return }
        var location = contentRange.location
        let end = NSMaxRange(contentRange)
        while location < end {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            // Skip leading spaces, then conceal a `>` plus one optional space.
            var index = lineRange.location
            while index < NSMaxRange(lineRange), index < end, ns.character(at: index) == 0x20 { index += 1 }
            if index < end, ns.character(at: index) == 0x3E { // `>`
                var markerLength = 1
                if index + 1 < end, ns.character(at: index + 1) == 0x20 { markerLength = 2 }
                attributed.addAttributes(collapse, range: NSRange(location: index, length: markerLength))
                // Render a task / bullet written on this body line, reusing the
                // quoted-construct helpers (a callout body is `> …` like a quote).
                let bodyLine = NSRange(location: lineRange.location, length: min(NSMaxRange(lineRange), end) - lineRange.location)
                applyQuotedTaskStyle(in: attributed, lineRange: bodyLine, innerStart: index + markerLength, source: ns)
                applyQuotedUnorderedListStyle(in: attributed, lineRange: bodyLine, innerStart: index + markerLength, source: ns)
                applyQuotedOrderedListStyle(in: attributed, lineRange: bodyLine, innerStart: index + markerLength, source: ns)
            }
            location = NSMaxRange(lineRange)
        }
    }
}
