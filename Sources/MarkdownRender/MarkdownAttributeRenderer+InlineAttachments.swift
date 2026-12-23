import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// When a `:name:` emoji span is concealed, draws the glyph via an
    /// `NSTextAttachment` on the span's leading character and collapses the
    /// remaining shortcode characters to zero visible width, keeping the
    /// literal source intact. When revealed, leaves the literal text styled.
    func applyEmojiAttachmentIfNeeded(
        to attributed: NSMutableAttributedString,
        span: MarkdownSpan,
        visibility: MarkupVisibility
    ) {
        guard case let .emoji(name) = span.kind,
              visibility == .concealed,
              span.sourceRange.length > 1,
              let glyph = EmojiShortcodes.emoji(for: name.lowercased()) else {
            return
        }

        guard let rendering = cachedEmojiRendering(emoji: glyph, pointSize: CGFloat(settings.bodyFontSize))
        else { return }
        applyInlineImageGlyph(
            to: attributed,
            sourceRange: span.sourceRange,
            artwork: .image(rendering.image),
            drawSize: rendering.drawSize,
            baselineOffset: rendering.baselineOffset
        )
    }

    /// When a `<ruby>BASE<rt>READING</rt></ruby>` span is concealed, paints the
    /// base text with the furigana centered above it via the inline-image-glyph
    /// path and collapses the markup characters to zero visible width, keeping
    /// the literal source intact. When revealed, leaves the literal text styled.
    func applyRubyAttachmentIfNeeded(
        to attributed: NSMutableAttributedString,
        span: MarkdownSpan,
        source: String,
        visibility: MarkupVisibility
    ) {
        guard case let .ruby(reading) = span.kind,
              visibility == .concealed,
              span.contentRange.location != NSNotFound,
              span.contentRange.length > 0,
              span.sourceRange.length > 1 else {
            return
        }

        let base = (source as NSString).substring(with: span.contentRange)
        guard !base.isEmpty else { return }

        guard let rendering = cachedRubyRendering(
            base: base,
            reading: reading,
            pointSize: CGFloat(settings.bodyFontSize),
            color: settings.palette.color(.text)
        ) else { return }
        applyInlineImageGlyph(
            to: attributed,
            sourceRange: span.sourceRange,
            artwork: .image(rendering.image),
            drawSize: rendering.drawSize,
            baselineOffset: rendering.baselineOffset
        )
    }

    /// Paints an inline rendered image (emoji, inline math, alert icon) over
    /// the concealed `sourceRange`. The leading carrier character reserves the
    /// image's width via `.kern` (kept at the body font so line height stays
    /// normal); the remaining markup characters collapse to zero width. The
    /// text view paints the image (see MarkdownTextView.drawInlineImageGlyphs).
    /// NSTextAttachment cannot be used — TextKit 2 strips attachments off
    /// non-U+FFFC characters.
    func applyInlineImageGlyph(
        to attributed: NSMutableAttributedString,
        sourceRange: NSRange,
        artwork: MarkdownGlyphArtwork,
        drawSize: CGSize,
        baselineOffset: CGFloat,
        trailingGap: CGFloat? = nil,
        carrierFont: PlatformFont? = nil
    ) {
        guard sourceRange.length >= 1, NSMaxRange(sourceRange) <= attributed.length else { return }
        let font = carrierFont ?? bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        let carrier = NSRange(location: sourceRange.location, length: 1)
        let carrierChar = (attributed.string as NSString).substring(with: carrier)
        let naturalWidth = (carrierChar as NSString).size(withAttributes: [.font: font]).width
        // Reserve the image's width on the carrier glyph, with a small gap when a
        // letter follows directly. A space brings its own room, and punctuation
        // belongs right after the image.
        let trailingGap = trailingGap
            ?? (followingCharacterSeparatesNaturally(in: attributed, after: sourceRange) ? 0 : 2)
        // A narrow formula takes less room than the hidden character under it.
        let kern = drawSize.width - naturalWidth + trailingGap
        attributed.addAttributes([
            .hiMarkdownInlineImageGlyph: MarkdownInlineImageGlyph(
                artwork: artwork,
                drawSize: drawSize,
                baselineOffset: baselineOffset
            ),
            .foregroundColor: PlatformColor.clear,
            .font: font,
            .kern: kern
        ], range: carrier)
        if sourceRange.length > 1 {
            // Collapse the concealed source under the image to negligible width
            // (a 1pt font still advances ~0.5pt/char, which would push following
            // text past the image's right edge).
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: MarkdownAttributeRenderer.concealedMarkupFont,
                .kern: 0
            ], range: NSRange(location: sourceRange.location + 1, length: sourceRange.length - 1))
        }
    }

    /// Whether the text after `range` needs no added gap: whitespace,
    /// punctuation or the end of the text.
    private func followingCharacterSeparatesNaturally(in attributed: NSAttributedString, after range: NSRange) -> Bool {
        let end = NSMaxRange(range)
        guard end < attributed.length else { return true }
        let next = (attributed.string as NSString).substring(with: NSRange(location: end, length: 1))
        return next.rangeOfCharacter(from: .whitespacesAndNewlines.union(.punctuationCharacters)) != nil
    }

    /// When an inline `$...$` span is concealed and the syntax option is on,
    /// draws the converted math via a custom inline-image glyph on the leading
    /// `$` and collapses the remaining source characters to zero visible width,
    /// keeping the literal source intact. When revealed, leaves the literal
    /// monospace/tinted styling from the `.inlineMath` arm in place.
    func applyInlineMathAttachmentIfNeeded(
        to attributed: NSMutableAttributedString,
        span: MarkdownSpan,
        source: String,
        visibility: MarkupVisibility,
        equationNumbers: () -> [String: Int]
    ) {
        guard case .inlineMath = span.kind,
              syntaxOptions.inlineMath,
              visibility == .concealed,
              span.contentRange.location != NSNotFound,
              span.contentRange.length > 0,
              span.sourceRange.length > 1 else {
            return
        }

        let rawLatex = (source as NSString).substring(with: span.contentRange)
        guard !rawLatex.isEmpty else {
            return
        }
        // `\ref{key}` / `\eqref{key}` render as the referenced equation's
        // number; everything else renders literally.
        let latex = MarkdownEquationLabels.resolvedReference(latex: rawLatex, numbers: equationNumbers) ?? rawLatex

        guard let formula = MathFormula(
            latex: latex,
            display: false,
            definitions: mathDefinitions?.formulas(for: latex, at: span.contentRange.location) ?? [],
            pointSize: CGFloat(settings.bodyFontSize),
            color: settings.palette.color(.text)
        ) else { return }
        applyInlineImageGlyph(
            to: attributed,
            sourceRange: span.sourceRange,
            artwork: .formula(formula),
            drawSize: formula.size,
            baselineOffset: -formula.baselineDepth
        )
    }
}
