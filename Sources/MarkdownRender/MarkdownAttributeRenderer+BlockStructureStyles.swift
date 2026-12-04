import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Typing prose on a rule removes the concealed rule attributes as part
    /// of that edit, so the new text is visible before the scheduled repaint.
    func needsImmediateThematicBreakExit(at location: Int, in storage: NSAttributedString) -> Bool {
        guard storage.length > 0, (0...storage.length).contains(location) else { return false }
        let left = max(0, location - 1)
        let right = min(location, storage.length - 1)
        guard storage.attribute(.hiMarkdownThematicBreakLine, at: left, effectiveRange: nil) != nil
            || storage.attribute(.hiMarkdownThematicBreakLine, at: right, effectiveRange: nil) != nil else { return false }
        let source = storage.string as NSString
        var start = 0
        var end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
        guard start < end, storage.attribute(.hiMarkdownThematicBreakLine, at: start, effectiveRange: nil) != nil else { return false }
        return !parser.isThematicBreakLine(source.substring(with: NSRange(location: start, length: end - start)))
    }

    /// The overlay paints the rule through the middle of a body-sized caret
    /// line. Keep the same vertical band on focus changes and while typing.
    func applyThematicBreakStyle(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 0
        let bodySize = CGFloat(settings.bodyFontSize)
        paragraph.minimumLineHeight = bodySize
        paragraph.maximumLineHeight = bodySize
        let margin = 10 * bodySize / 17.0
        paragraph.paragraphSpacingBefore = margin
        paragraph.paragraphSpacing = margin

        attributed.addAttributes([
            .paragraphStyle: paragraph,
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownGeneratedBlockLine: true,
            .hiMarkdownThematicBreakLine: true,
            .hiMarkdownFrozenBlockMarkup: true
        ], range: block.sourceRange)
    }

    func headingFontSize(forLevel level: Int) -> CGFloat {
        MarkdownHeadingScale.fontSize(forLevel: level, bodyFontSize: settings.bodyFontSize)
    }

    func headingParagraphStyle(paragraphSpacingBefore: CGFloat = 0, paragraphSpacing: CGFloat) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        // Scale spacing with the body font size (like the heading sizes) so the
        // gap stays proportional at any zoom. `scale == 1` at the default 17.
        let scale = CGFloat(settings.bodyFontSize) / 17.0
        paragraph.paragraphSpacingBefore = paragraphSpacingBefore * scale
        paragraph.paragraphSpacing = paragraphSpacing * scale
        return paragraph
    }

    /// Indent for a blockquote line, one step per nesting level so `> >` quotes
    /// sit progressively further in. Step matches the accent-bar spacing in
    /// `drawBlockListBlockquoteBars` so content always clears the innermost bar.
    static let quoteIndentStep: CGFloat = 18

    func quoteParagraphStyle(depth: Int = 1) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15
        let indent = Self.quoteIndentStep * CGFloat(max(1, depth))
        paragraph.headIndent = indent
        paragraph.firstLineHeadIndent = indent
        paragraph.paragraphSpacing = 8 * CGFloat(settings.bodyFontSize) / 17.0
        return paragraph
    }

    func metadataBlockAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.05
        paragraph.paragraphSpacing = 3

        return [
            // Use the theme's code font and scale with the body size (== 13 at the
            // default 17) instead of a fixed system mono, so front matter stays in
            // the theme's typographic key and grows when the editor is zoomed.
            .font: codeFont(ofSize: CGFloat(settings.bodyFontSize) - 4),
            .foregroundColor: metadataBlockTextColor,
            .paragraphStyle: paragraph
        ]
    }

    var metadataBlockTextColor: PlatformColor {
        settings.palette.color(.secondaryText).withAlphaComponent(0.82)
    }

    /// A subtle rounded "card" background for a front-matter metadata block. Drawn
    /// by the same panel renderer as code blocks (via `.hiMarkdownCodeBlock`), but
    /// with a fainter neutral tint and no language label, so the document's
    /// metadata reads as a distinct card set apart from the body rather than as a
    /// run of dimmed prose.
    func metadataPanelBackground(blockOriginID: Int) -> MarkdownCodeBlockBackground {
        MarkdownCodeBlockBackground(
            fill: settings.palette.color(.secondaryText).withAlphaComponent(0.06),
            border: settings.palette.color(.secondaryText).withAlphaComponent(0.18),
            labelColor: settings.palette.color(.secondaryText),
            blockOriginID: blockOriginID,
            language: nil
        )
    }

    func alertAccentColor(for kind: MarkdownBlock.AlertKind) -> PlatformColor {
        MarkdownAttributeRenderer.alertAccent(for: kind, prefersDark: settings.palette.theme.prefersDarkAppearance)
    }

    /// Styles one blockquote line: dimmed text indented per nesting depth,
    /// with the `> ` marker run collapsed. Frozen render: the text view paints
    /// the left-edge bars (one per nesting level, `drawBlockListBlockquoteBars`)
    /// as the quote's visual identity, so the marker run stays collapsed even
    /// while the caret is inside the quote — every level, not just the first.
    /// The frozen-markup tag keeps a resting caret out of the collapsed run
    /// (typing there would silently produce `x> quote`).
    func styleQuoteBlock(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        let quoteMarker = MarkdownBlockquote.markerRun(atLineStart: block.sourceRange.location, in: source as NSString)
        guard !visibilityPolicy.showsEmptyQuoteSource(block, marker: quoteMarker.range) else { return }
        attributed.addAttributes([
            .paragraphStyle: quoteParagraphStyle(depth: quoteMarker.depth),
            .foregroundColor: settings.palette.color(.secondaryText)
        ], range: block.sourceRange)
        styleReadableBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)
        if quoteMarker.depth > 0,
           NSMaxRange(quoteMarker.range) <= attributed.length {
            attributed.addAttributes([
                .font: PlatformFont.systemFont(ofSize: 0.1),
                .foregroundColor: PlatformColor.clear,
                .hiMarkdownFrozenBlockMarkup: true
            ], range: quoteMarker.range)
        }
        let innerStart = NSMaxRange(quoteMarker.range)
        let ns = source as NSString
        applyQuotedHeadingStyle(in: attributed, lineRange: block.sourceRange, innerStart: innerStart, source: ns)
        applyQuotedTaskStyle(in: attributed, lineRange: block.sourceRange, innerStart: innerStart, source: ns)
        applyQuotedUnorderedListStyle(in: attributed, lineRange: block.sourceRange, innerStart: innerStart, source: ns)
        applyQuotedOrderedListStyle(in: attributed, lineRange: block.sourceRange, innerStart: innerStart, source: ns)
        applyQuotedAlertStyle(in: attributed, lineRange: block.sourceRange, innerStart: innerStart, source: ns)
    }

    /// Theme-appearance-aware accent for an alert callout (the left bar + tint).
    /// Keeps the semantic hue per kind but uses tuned values rather than raw
    /// neon system colors: deeper on a light ground (so the bar and especially
    /// the warning amber clear contrast and don't clash with warm/desaturated
    /// themes like Sepia or Solstice), brighter on a dark ground. For an `auto`
    /// theme (`prefersDark == nil`) the color resolves dynamically per the live
    /// appearance.
    static func alertAccent(for kind: MarkdownBlock.AlertKind, prefersDark: Bool?) -> PlatformColor {
        func pick(_ dark: Bool) -> PlatformColor {
            let hex: String
            switch kind {
            case .note: hex = dark ? "#4C9DF0" : "#2F6FB5"
            case .tip: hex = dark ? "#43C06A" : "#2E8B52"
            case .important: hex = dark ? "#A98BFA" : "#7C4DD0"
            case .warning: hex = dark ? "#E3B341" : "#B8860B"
            case .caution: hex = dark ? "#F26D6D" : "#C0392B"
            }
            return ThemeColor.color(fromHex: hex) ?? .systemBlue
        }
        if let prefersDark {
            return pick(prefersDark)
        }
        return PlatformColor.dynamic { isDark in pick(isDark) }
    }
}
