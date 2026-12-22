import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func styleAlertBlock(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: NSString,
        kind: MarkdownBlock.AlertKind,
        markerVisibility: MarkupVisibility,
        restrictedTo: NSRange?
    ) {
        let renderedRange = restrictedTo.map { NSIntersectionRange(block.sourceRange, $0) } ?? block.sourceRange
        guard renderedRange.length > 0 else { return }
        attributed.addAttributes([
            .paragraphStyle: quoteParagraphStyle(),
            .foregroundColor: settings.palette.color(.secondaryText)
        ], range: renderedRange)

        if let header = block.markupRange, MarkdownRenderRange.intersects(header, renderedRange) {
            styleAlertHeader(in: attributed, range: header, source: source, kind: kind, visibility: markerVisibility)
        }

        let body = NSIntersectionRange(block.contentRange, renderedRange)
        concealAlertBodyQuoteMarkers(in: attributed, contentRange: body, source: source, collapse: [
            .foregroundColor: PlatformColor.clear,
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .hiMarkdownFrozenBlockMarkup: true
        ])
        if NSMaxRange(renderedRange) == NSMaxRange(block.sourceRange) {
            applyAlertSeparatorMargin(in: attributed, block: block, source: source)
        }
    }

    func styleAlertHeader(
        in attributed: NSMutableAttributedString,
        range: NSRange,
        source: NSString,
        kind: MarkdownBlock.AlertKind,
        visibility: MarkupVisibility
    ) {
        guard range.location != NSNotFound, range.length > 0,
              NSMaxRange(range) <= source.length, NSMaxRange(range) <= attributed.length else { return }
        let open = source.range(of: "[!", range: range)
        guard open.location != NSNotFound else { return }
        let afterOpen = NSMaxRange(open)
        let close = source.range(of: "]", range: NSRange(location: afterOpen, length: NSMaxRange(range) - afterOpen))
        guard close.location != NSNotFound else { return }

        let accent = alertAccentColor(for: kind)
        let marker = NSRange(location: open.location, length: NSMaxRange(close) - open.location)
        attributed.addAttributes([
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .bold),
            .foregroundColor: accent
        ], range: marker)
        guard visibility == .concealed else { return }

        let collapse: [NSAttributedString.Key: Any] = [
            .foregroundColor: PlatformColor.clear,
            .font: MarkdownAttributeRenderer.concealedMarkupFont
        ]
        if open.location > range.location {
            attributed.addAttributes(
                collapse,
                range: NSRange(location: range.location, length: open.location - range.location)
            )
        }
        attributed.addAttributes(collapse, range: open)
        attributed.addAttributes(collapse, range: close)
        let icon = MarkdownAlertIconAttachment(kind: kind, color: accent, pointSize: CGFloat(settings.bodyFontSize))
        if let image = icon.image {
            applyInlineImageGlyph(
                to: attributed,
                sourceRange: NSRange(location: open.location, length: 1),
                artwork: .image(image),
                drawSize: icon.bounds.size,
                baselineOffset: icon.bounds.origin.y,
                trailingGap: icon.trailingGap
            )
        }
    }

    /// A larger margin below the callout's last line. The tinted band
    /// (`alertBackgroundRect`) stops at the last line's text, excluding this
    /// margin, so consecutive callouts read as separate cards with a clear gap
    /// instead of one continuous tinted column.
    private func applyAlertSeparatorMargin(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source ns: NSString
    ) {
        let probe = max(block.sourceRange.location, NSMaxRange(block.sourceRange) - 1)
        let clamped = NSIntersectionRange(
            ns.lineRange(for: NSRange(location: probe, length: 0)),
            NSRange(location: 0, length: attributed.length)
        )
        guard clamped.length > 0,
              let para = (attributed.attribute(
                  .paragraphStyle,
                  at: clamped.location,
                  effectiveRange: nil
              ) as? NSParagraphStyle)?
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
                let bodyLine = NSRange(
                    location: lineRange.location,
                    length: min(NSMaxRange(lineRange), end) - lineRange.location
                )
                applyQuotedTaskStyle(in: attributed, lineRange: bodyLine, innerStart: index + markerLength, source: ns)
                applyQuotedUnorderedListStyle(
                    in: attributed,
                    lineRange: bodyLine,
                    innerStart: index + markerLength,
                    source: ns
                )
                applyQuotedOrderedListStyle(
                    in: attributed,
                    lineRange: bodyLine,
                    innerStart: index + markerLength,
                    source: ns
                )
            }
            location = NSMaxRange(lineRange)
        }
    }
}
