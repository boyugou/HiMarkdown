import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Styles the header of a callout and the lines of its body, which are lines of a quote.
    internal func styleAlertBlock(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: NSString,
        kind: MarkdownBlock.AlertKind,
        visibilityPolicy: MarkupVisibilityPolicy,
        lists: inout MarkdownListIndent.DepthResolver,
        restrictedTo: NSRange?
    ) {
        let header = source.lineRange(for: NSRange(location: block.sourceRange.location, length: 0))
        let window = restrictedTo.map { source.lineRange(for: $0) }
        var location = window.map { max(header.location, $0.location) } ?? header.location
        let end = min(NSMaxRange(block.sourceRange), window.map(NSMaxRange) ?? .max)
        while location < end {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            defer { location = NSMaxRange(line) }
            let text = NSRange(
                location: line.location,
                length: source.contentsEnd(ofLineAt: line.location) - line.location
            )
            if line.location == header.location {
                attributed.insetParagraphs(
                    leading: metrics.quoteTextIndent(ofLineAt: line.location, depth: 1, source: source, lists: &lists),
                    trailing: metrics.calloutTrailingPadding, in: line
                )
                styleAlertHeader(
                    in: attributed, range: block.markupRange ?? text, source: source, kind: kind,
                    visibility: visibilityPolicy.markupVisibility(for: block)
                )
                continue
            }
            styleQuotedLine(
                in: attributed, line: text, markers: MarkdownBlockquote.markerRun(
                    atLineStart: line.location,
                    in: source
                ),
                holdsCode: block.quotedCodeRanges.contains { NSLocationInRange(line.location, $0) },
                source: source, visibilityPolicy: visibilityPolicy, lists: &lists
            )
            // Pictures and formulas in the line need to know its width.
            attributed.insetParagraphs(leading: 0, trailing: metrics.calloutTrailingPadding, in: line)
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

        let color = Self.alertTitleColor(for: kind, prefersDark: settings.palette.theme.prefersDarkAppearance)
        let marker = NSRange(location: open.location, length: NSMaxRange(close) - open.location)
        attributed.addAttributes([
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize), weight: .bold),
            .foregroundColor: color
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
        let icon = MarkdownAlertIconAttachment(kind: kind, color: color, pointSize: CGFloat(settings.bodyFontSize))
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
}
