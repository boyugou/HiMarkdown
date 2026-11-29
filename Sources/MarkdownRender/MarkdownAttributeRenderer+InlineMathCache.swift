import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// The baked inline-math glyph for `latex`, reusing the cached result when
    /// the body, point size, and color are unchanged. Building the attachment is
    /// a synchronous MathJax/TextKit rasterization, so caching makes a repeat
    /// render of an unchanged expression (resize settle, caret move, an edit
    /// elsewhere, font zoom, appearance toggle) a dictionary lookup — the same
    /// treatment `cachedBlockMathImage` gives display math. Returns nil when the
    /// expression does not bake to an image (e.g. off the main thread).
    func cachedInlineMathRendering(
        latex: String,
        pointSize: CGFloat,
        color: PlatformColor
    ) -> MarkdownInlineMathImageCache.Rendered? {
        let key = MarkdownInlineMathImageCache.Key(latex: latex, pointSize: pointSize, color: color)
        if let cached = inlineMathImageCache.rendering(for: key) {
            return cached
        }
        let factory = MarkdownInlineMathAttachment(latex: latex, pointSize: pointSize, color: color)
        // A rich expression awaiting its asynchronous MathJax raster bakes no image
        // and must not be cached: pinning the provisional result would shadow the
        // real glyph the rasterizer's re-render produces. Mirrors how
        // `cachedBlockMathImage` skips the cache for a not-yet-ready block.
        if factory.richLayoutPending { return nil }
        guard let image = factory.image else { return nil }
        let rendering = MarkdownInlineMathImageCache.Rendered(
            image: image,
            drawSize: factory.bounds.size,
            baselineOffset: factory.bounds.origin.y
        )
        inlineMathImageCache.insert(rendering, for: key)
        return rendering
    }
}
