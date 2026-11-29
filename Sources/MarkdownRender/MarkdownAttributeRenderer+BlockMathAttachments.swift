import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// When a `$$...$$` block is concealed, renders its body (natively or via
    /// MathJax) and paints it through a custom block-image glyph on the body's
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

        // Conceal the body before rendering. MathJax/native layout should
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
        // the light canvas. Normalized upright (see `cachedBlockMathImage`).
        guard let uprightImage = cachedBlockMathImage(
            latex: body,
            pointSize: blockMathPointSize,
            color: settings.palette.color(.text)
        ) else {
            return
        }

        // Cap the draw width at the live text column (never above 680pt); height
        // in lockstep. A fixed 680 over-reserved on a narrow column, and because
        // the iOS overlay draws the block image at its reserved size without a
        // draw-time clamp, a wide equation overflowed and clipped on the right.
        let widthCap = width > 0 ? min(width, 680) : 680
        let fit = min(1, widthCap / max(1, uprightImage.size.width))
        let drawSize = CGSize(width: ceil(uprightImage.size.width * fit), height: ceil(uprightImage.size.height * fit))
        // Reserve the math image's height on the carrier line via a tall clear
        // font; the text view paints the image over it (see
        // drawBlockImageGlyphs). NSTextAttachment cannot be used — TextKit 2
        // strips attachments off non-U+FFFC characters.
        let anchorParagraph = NSMutableParagraphStyle()
        anchorParagraph.lineBreakMode = .byClipping
        anchorParagraph.maximumLineHeight = drawSize.height
        anchorParagraph.minimumLineHeight = drawSize.height
        // No overlay (n) when the body self-numbers, to avoid double-labeling (see `bodySelfNumbers`).
        let drawnNumber = MarkdownEquationLabels.bodySelfNumbers(body) ? nil : equationNumber
        attributed.addAttributes([
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(
                image: uprightImage,
                drawSize: drawSize,
                alignment: .center,
                equationNumber: drawnNumber,
                equationNumberColor: settings.palette.color(.secondaryText).withAlphaComponent(0.82)
            ),
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: max(1, drawSize.height)),
            .paragraphStyle: anchorParagraph
        ], range: NSRange(location: contentRange.location, length: 1))

        collapseConcealedInteriorLines(in: attributed, body: body, contentRange: contentRange)
    }

    /// Renders an active (being-edited) math block's body to an upright image
    /// for the live preview shown below its source. Returns nil when the body
    /// doesn't render. Mirrors `applyBlockMathAttachmentIfNeeded`'s rendering.
    func renderedMathPreview(for block: MarkdownBlock, source: String) -> (image: PlatformImage, drawSize: CGSize)? {
        let contentRange = block.contentRange
        let ns = source as NSString
        guard contentRange.location != NSNotFound,
              contentRange.length > 0,
              NSMaxRange(contentRange) <= ns.length else {
            return nil
        }
        let body = ns.substring(with: contentRange)
        guard let uprightImage = cachedBlockMathImage(
            latex: body,
            pointSize: blockMathPointSize,
            color: settings.palette.color(.text)
        ) else {
            return nil
        }
        let drawSize = CGSize(width: ceil(uprightImage.size.width), height: ceil(uprightImage.size.height))
        return (uprightImage, drawSize)
    }

    /// Renders a block-math body to an upright, ready-to-draw image, reusing the
    /// cached result when the body, point size, and color are unchanged. Returns
    /// nil when the body does not render to a positive-size image.
    ///
    /// `BlockMathRenderer` composites fractions/scripts with extra
    /// `lockFocusFlipped` passes that leave the image vertically mirrored under
    /// the manual `drawBlockImageGlyphs` overlay, so the result is normalized
    /// upright once before caching.
    func cachedBlockMathImage(latex: String, pointSize: CGFloat, color: PlatformColor) -> PlatformImage? {
        let key = MarkdownBlockMathImageCache.Key(latex: latex, pointSize: pointSize, color: color)
        if let cached = blockMathImageCache.image(for: key) {
            return cached
        }
        guard case let .rendered(image) = BlockMathRenderer.layout(latex: latex, pointSize: pointSize, color: color),
              image.size.width > 0, image.size.height > 0 else {
            return nil
        }
        let uprightImage = verticallyFlipped(image)
        blockMathImageCache.insert(uprightImage, for: key)
        return uprightImage
    }

    private var blockMathPointSize: CGFloat {
        // Display math reads as proportionally small at the body size (math
        // glyphs carry more internal whitespace than text), so a display block
        // is rendered a clear step larger than body text for prominence — the
        // 1.25 factor keeps that prominence near the conventional display-math
        // ratio. Inline math stays matched to the body elsewhere.
        CGFloat(settings.bodyFontSize) * 1.25
    }

    /// Normalizes the block-math renderer's output to the orientation the
    /// platform's glyph-overlay draw path expects.
    ///
    /// macOS draws the cached image with `respectFlipped: true` into the flipped
    /// `NSTextView`, which inverts it once at draw time; the renderer's raster is
    /// pre-flipped here so that draw-time inversion lands it upright. iOS draws
    /// the same image with a plain `UIImage.draw(in:)` in a top-left context, so
    /// it must NOT be pre-flipped — the renderer's raster is already upright.
    private func verticallyFlipped(_ image: PlatformImage) -> PlatformImage {
        #if canImport(AppKit)
        let size = image.size
        let flipped = PlatformImage(size: size)
        flipped.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
        }
        image.draw(at: .zero, from: CGRect(origin: .zero, size: size), operation: .sourceOver, fraction: 1)
        flipped.unlockFocus()
        return flipped
        #else
        return image
        #endif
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
