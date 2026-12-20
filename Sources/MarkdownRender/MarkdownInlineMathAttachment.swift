import MarkdownCore
import PlatformKit

/// Renders an inline-math expression in place of a concealed `$...$` span.
/// Image-based for TextKit 2. Stacked / radical / environment expressions
/// route through MathJax-SVG; plain symbols and scripts use the crisp
/// baseline-aligned Unicode renderer.
public final class MarkdownInlineMathAttachment: NSTextAttachment {
    public let latex: String
    public let pointSize: CGFloat
    /// True when the expression needs MathJax rich layout (`requiresRichLayout`)
    /// but its rendered image was not ready on this pass. The iOS SVG rasterizer
    /// renders asynchronously and returns nil on a cache miss, so the attachment
    /// would otherwise bake and serve the Unicode/raw-LaTeX fallback; the cache
    /// must skip a pending attachment so the real render — applied on the
    /// re-render the rasterizer triggers — is not shadowed by a pinned fallback.
    /// macOS decodes the SVG synchronously, so this is always false there.
    public let richLayoutPending: Bool
    private let cachedImage: PlatformImage?
    private let attachmentRect: CGRect

    public init(latex: String, pointSize: CGFloat, color: PlatformColor) {
        self.latex = latex
        self.pointSize = pointSize
        guard Thread.isMainThread else {
            cachedImage = nil
            attachmentRect = .zero
            richLayoutPending = false
            super.init(data: nil, ofType: nil)
            return
        }
        let baked: (image: PlatformImage?, rect: CGRect, pending: Bool) = MainActor.assumeIsolated {
            let isRich = InlineMathRenderer.requiresRichLayout(latex)
            let mathJax: MathJaxSVGImage.Rendering? = isRich
                ? MathJaxSVGRenderer.shared.svg(forLatex: latex, display: false)
                    .flatMap { MathJaxSVGImage.rendering(fromSVG: $0, pointSize: pointSize, color: color) }
                : nil
            if let mathJax {
                let tinted = mathJax.image.tintedToTextColor(color)
                let size = CGSize(width: ceil(tinted.size.width), height: ceil(tinted.size.height))
                return (
                    MarkdownInlineMathAttachment.rasterize(tinted, to: size),
                    CGRect(x: 0, y: -mathJax.baselineDepth, width: size.width, height: size.height),
                    false
                )
            }
            // A rich expression whose MathJax image is not ready must NOT fall back
            // to the Unicode renderer: for an unknown command that renderer passes
            // the raw LaTeX through as literal text, and the cache would pin that
            // bitmap even after the asynchronous SVG lands. Report it pending and
            // bake nothing; the span stays as its concealed source until the
            // rasterizer's re-render swaps in the real glyph (mirrors block math).
            if isRich {
                return (nil, .zero, true)
            }
            let attributed = InlineMathRenderer.attributedString(forLatex: latex, pointSize: pointSize, color: color)
            let (image, descent) = MarkdownInlineMathAttachment.baselineAlignedImage(for: attributed)
            // bounds.origin.y is the image bottom's offset from the text baseline
            // (negative = below). Pinning it to the laid-out content descent sits
            // the math on the surrounding text baseline instead of floating high.
            return (image, CGRect(x: 0, y: -descent, width: image.size.width, height: image.size.height), false)
        }
        self.cachedImage = baked.image
        self.attachmentRect = baked.rect
        self.richLayoutPending = baked.pending
        super.init(data: nil, ofType: nil)
        if let cachedImage {
            self.image = cachedImage
            self.bounds = attachmentRect
            // TextKit 1 (`NSLayoutManager`, used by the offscreen table-grid
            // raster) sizes and draws an attachment through its cell, which AppKit
            // normally synthesizes from the real `.image`. Because the `image`
            // setter here is a deliberate no-op (the getter serves `cachedImage`),
            // that synthesis never happens and the glyph lays out at ~1pt, so a
            // `$…$` table cell came out blank. An explicit image cell restores
            // correct sizing and drawing. (The live editor is TextKit 2, which
            // drops attachments entirely and paints math via a glyph overlay, so
            // this cell only matters on the raster path.)
            // The image cell otherwise rests on the text baseline, ignoring the
            // `bounds` depth TextKit 2 honors, so a tall inline expression in a
            // table cell floated above the baseline. Carry the same depth through
            // an overridden baseline offset (`bounds.origin.y`, i.e. `-depth`) so
            // the cell's content drops to sit that far below the baseline and both
            // layout engines seat the math identically.
            // `init(imageCell:)` is main-actor-isolated; this runs only after the
            // `Thread.isMainThread` guard above, so assume isolation explicitly
            // (matching the image-baking block).
            #if canImport(AppKit)
            let cell = MainActor.assumeIsolated { BaselineOffsetImageCell(imageCell: cachedImage) }
            cell.baselineOffset = CGPoint(x: 0, y: attachmentRect.origin.y)
            attachmentCell = cell
            #endif
        }
    }

    required init?(coder: NSCoder) {
        latex = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = nil
        attachmentRect = .zero
        richLayoutPending = false
        super.init(coder: coder)
    }

    // `NSTextAttachment`'s own unarchiving routes through `init(data:ofType:)`,
    // so a subclass that declares designated initializers must override it (with
    // safe defaults, like `init?(coder:)`) or archiving a text storage that
    // contains this attachment traps on an unimplemented initializer.
    public override init(data contentData: Data?, ofType uti: String?) {
        latex = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = nil
        attachmentRect = .zero
        richLayoutPending = false
        super.init(data: contentData, ofType: uti)
    }

    public override var image: PlatformImage? {
        get { cachedImage }
        set {}
    }

    public override func attachmentBounds(
        for textContainer: NSTextContainer?,
        proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        attachmentRect
    }

    /// Rasterizes a single-line math attributed string tightly and returns the
    /// image together with the content's descent below its baseline. The caller
    /// negates the descent into `bounds.origin.y` so the image aligns to the
    /// surrounding text baseline rather than being vertically centered.
    ///
    /// The string is drawn bottom-aligned in the non-flipped `lockFocus` context,
    /// so its baseline sits exactly `descent` above the image bottom; the descent
    /// is taken from the unrounded laid-out height (rounding pads the image top,
    /// which stays transparent and does not move the baseline).
    private static func baselineAlignedImage(for attributed: NSAttributedString) -> (PlatformImage, CGFloat) {
        guard attributed.length > 0 else {
            return (PlatformGraphics.image(size: CGSize(width: 1, height: 1)) { _ in }, 0)
        }
        let storage = NSTextStorage(attributedString: attributed)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        ))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)

        let used = layoutManager.usedRect(for: container)
        let baselineFromTop = layoutManager.location(forGlyphAt: 0).y
        let descent = used.height - baselineFromTop
        let size = CGSize(width: max(ceil(used.width), 1), height: max(ceil(used.height), 1))

        // The text is bottom-aligned so its baseline sits exactly `descent` above
        // the image bottom; any height padding from `ceil` stays transparent at
        // the top and does not move the baseline.
        #if canImport(AppKit)
        let image = PlatformImage(size: size)
        image.lockFocus()
        PlatformColor.clear.setFill()
        CGRect(origin: .zero, size: size).fill()
        attributed.draw(at: CGPoint(x: -used.minX, y: 0))
        image.unlockFocus()
        #else
        let image = PlatformGraphics.image(size: size) { _ in
            attributed.draw(at: CGPoint(x: -used.minX, y: size.height - used.height))
        }
        #endif
        return (image, descent)
    }

    /// Re-bakes a MathJax-path image to the size the inline glyph overlay draws,
    /// in the orientation that platform's overlay expects (see the inline
    /// comment). Exposed to tests so the orientation can be verified
    /// deterministically with a synthetic image, without a live MathJax render.
    public static func rasterizeForInlineOverlay(_ image: PlatformImage, to size: CGSize) -> PlatformImage {
        rasterize(image, to: size)
    }

    private static func rasterize(_ image: PlatformImage, to size: CGSize) -> PlatformImage {
        // Bake the image so each editor's inline glyph overlay seats it upright:
        //   - macOS draws the overlay `respectFlipped: true` into the flipped
        //     `NSTextView`, which inverts the bitmap at draw time, so the bitmap
        //     is baked pre-flipped here to cancel that inversion.
        //   - iOS draws the overlay with a plain `UIImage.draw(in:)` in a
        //     top-left context (no inversion), so the bitmap is baked upright —
        //     drawing it through a `scaleBy(1, -1)` context instead seated inline
        //     `\frac`/`\sqrt`/sum limits upside-down (radical bar at the bottom,
        //     exponents reading as subscripts).
        #if canImport(AppKit)
        let result = PlatformImage(size: size)
        result.lockFocus()
        PlatformColor.clear.setFill()
        CGRect(origin: .zero, size: size).fill()
        let flip = NSAffineTransform()
        flip.translateX(by: 0, yBy: size.height)
        flip.scaleX(by: 1, yBy: -1)
        flip.concat()
        image.draw(
            in: CGRect(origin: .zero, size: size),
            from: CGRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1.0
        )
        result.unlockFocus()
        return result
        #else
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        #endif
    }
}

#if canImport(AppKit)
/// An image attachment cell whose baseline offset is configurable. The default
/// `NSTextAttachmentCell` rests an image on the text baseline; math needs to sit
/// its content `depth` below the baseline (matching the TextKit 2 `bounds`
/// path), which `cellBaselineOffset()` is the only TextKit 1 hook for.
///
/// macOS-only: it backs the offscreen TextKit-1 table-grid raster. The live iOS
/// editor (and the macOS TextKit-2 editor) paint inline math via the glyph
/// overlay, not an attachment cell.
private final class BaselineOffsetImageCell: NSTextAttachmentCell {
    // `cellBaselineOffset()` is a nonisolated protocol requirement, so it cannot
    // read main-actor state. The offset is set once when the attachment is built
    // and only read during main-thread TextKit 1 layout, so it is safe to treat
    // as nonisolated.
    nonisolated(unsafe) var baselineOffset: CGPoint = .zero
    override func cellBaselineOffset() -> CGPoint { baselineOffset }
}
#endif
