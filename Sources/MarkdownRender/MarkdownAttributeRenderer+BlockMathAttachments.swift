import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// When a `$$...$$` block is concealed, renders its body
    /// with MathJax and paints it through a custom block-image glyph on the body's
    /// leading character while collapsing the remaining body characters to zero
    /// visible width, keeping the literal source intact. The delimiter `$$`
    /// lines are collapsed by the `.mathBlockDelimiter` arm while the caret is
    /// outside the construct.
    ///
    /// A multi-line body renders too: its interior lines would otherwise sit as
    /// near-empty lines under the image, so a collapsing paragraph style is
    /// applied from the first interior newline onward. TextKit 2 keeps a small
    /// per-line floor, so a trailing residual of roughly a point per interior
    /// line remains; the image's own (first) line is left untouched.
    func applyBlockMathAttachmentIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        width: CGFloat = 0,
        equationNumber: Int? = nil
    ) {
        let contentRange = block.contentRange
        let nsSource = source as NSString
        guard contentRange.location != NSNotFound,
              contentRange.length > 0,
              contentRange.location + contentRange.length <= nsSource.length else {
            return
        }

        let body = nsSource.substring(with: contentRange)

        // Conceal the body before rendering. MathJax should
        // normally install a block-image glyph below; if rendering fails at
        // runtime, the reading surface should degrade to an empty math slot
        // instead of exposing a purple LaTeX source line while the fences are
        // hidden.
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: 1)
        ], range: contentRange)
        attributed.removeAttribute(.backgroundColor, range: contentRange)

        // Concrete palette text color, not dynamic labelColor: the equation image
        // is rasterized offscreen against the system appearance, so a forced-light
        // theme on a dark system would otherwise bake white glyphs that vanish on
        // the light canvas.
        guard let formula = blockFormula(latex: body, at: contentRange.location) else {
            return
        }

        // No number beside a body that shows its own (see `bodySelfNumbers`).
        let drawnNumber = MarkdownEquationLabels.bodySelfNumbers(body) ? nil : equationNumber
        // A wide formula shrinks to the column, and to the space its number
        // leaves, because the block is drawn at the size reserved here.
        let numberWidth = drawnNumber.map(MarkdownBlockImageGlyph.equationNumberWidth) ?? 0
        let widthCap = width > 0 ? max(1, min(width - numberWidth, 680)) : 680
        let fit = min(1, widthCap / max(1, formula.size.width))
        let drawSize = CGSize(width: ceil(formula.size.width * fit), height: ceil(formula.size.height * fit))
        // Keep the text metrics independent of the equation's display height.
        let anchorParagraph = NSMutableParagraphStyle()
        anchorParagraph.lineBreakMode = .byClipping
        anchorParagraph.maximumLineHeight = drawSize.height
        anchorParagraph.minimumLineHeight = drawSize.height
        // The paragraph above brings most of the space above the formula.
        let scale = CGFloat(settings.bodyFontSize) / 17
        anchorParagraph.paragraphSpacingBefore = 4 * scale
        anchorParagraph.paragraphSpacing = 12 * scale
        attributed.addAttributes([
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(
                formula: formula,
                drawSize: drawSize,
                equationNumber: drawnNumber,
                equationNumberColor: settings.palette.color(.secondaryText).withAlphaComponent(0.82)
            ),
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .paragraphStyle: anchorParagraph
        ], range: MarkdownRenderRange.firstCharacter(of: contentRange, in: attributed.string as NSString))

        collapseConcealedInteriorLines(in: attributed, body: body, contentRange: contentRange)
    }

    /// Renders an active (being-edited) math block's body to an image
    /// for the live preview shown below its source. Returns nil when the body
    /// doesn't render. Mirrors `applyBlockMathAttachmentIfNeeded`'s rendering.
    func renderedMathPreview(for block: MarkdownBlock, source: String) -> (formula: MathFormula, drawSize: CGSize)? {
        let contentRange = block.contentRange
        let ns = source as NSString
        guard contentRange.location != NSNotFound,
              contentRange.length > 0,
              NSMaxRange(contentRange) <= ns.length else {
            return nil
        }
        let body = ns.substring(with: contentRange)
        guard let formula = blockFormula(latex: body, at: contentRange.location) else {
            return nil
        }
        let drawSize = CGSize(width: ceil(formula.size.width), height: ceil(formula.size.height))
        return (formula, drawSize)
    }

    private func blockFormula(latex: String, at location: Int) -> MathFormula? {
        MathFormula(
            latex: latex,
            display: true,
            definitions: mathDefinitions?.formulas(for: latex, at: location) ?? [],
            pointSize: CGFloat(settings.bodyFontSize),
            color: settings.palette.color(.text)
        )
    }

    /// Collapses the line height of a concealed multi-line math body from its
    /// first interior newline to its end, so the rendered image is not trailed
    /// by near-empty source lines. No-op for a single-line body.
    private func collapseConcealedInteriorLines(
        in attributed: NSMutableAttributedString,
        body: String,
        contentRange: NSRange
    ) {
        let firstNewline = (body as NSString).rangeOfCharacter(from: .newlines)
        guard firstNewline.location != NSNotFound else { return }
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 0.01
        style.maximumLineHeight = 0.01
        style.lineSpacing = 0
        style.paragraphSpacing = 0
        style.paragraphSpacingBefore = 0
        let start = contentRange.location + firstNewline.location
        let length = contentRange.location + contentRange.length - start
        attributed.addAttribute(.paragraphStyle, value: style, range: NSRange(location: start, length: length))
    }
}
