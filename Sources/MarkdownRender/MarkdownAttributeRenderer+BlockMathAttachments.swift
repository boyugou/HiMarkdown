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
    /// near-empty lines under the image, so every line but the image's own is
    /// collapsed.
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

        // The lines of the source keep the spacing of source text otherwise,
        // which would stand above and below the formula.
        attributed.addAttribute(.paragraphStyle, value: Self.collapsedLineStyle, range: block.sourceRange)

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
        attributed.addAttributes([
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(
                formula: formula,
                drawSize: drawSize,
                equationNumber: drawnNumber,
                equationNumberColor: settings.palette.color(.secondaryText)
            ),
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        ], range: MarkdownRenderRange.firstCharacter(of: contentRange, in: nsSource))
        // The whole line, because the first character of a paragraph decides
        // its style, and that is the `$$` of a formula on one line.
        let anchorLine = nsSource.lineRange(for: NSRange(location: contentRange.location, length: 0))
        attributed.addAttribute(
            .paragraphStyle, value: anchorParagraph, range: NSIntersectionRange(anchorLine, block.sourceRange)
        )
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

    private static var collapsedLineStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 0.01
        style.maximumLineHeight = 0.01
        return style
    }
}
