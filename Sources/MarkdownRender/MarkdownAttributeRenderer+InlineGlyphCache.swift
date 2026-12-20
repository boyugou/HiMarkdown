import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// The baked emoji glyph for `emoji` at `pointSize`, reusing the cached result
    /// when unchanged. Building a `MarkdownEmojiAttachment` rasterizes the glyph
    /// into a bitmap; caching makes a repeat render of an unchanged shortcode a
    /// dictionary lookup, mirroring `cachedInlineMathRendering`. Returns nil when
    /// the glyph does not bake to an image (e.g. off the main thread).
    func cachedEmojiRendering(emoji: String, pointSize: CGFloat) -> MarkdownInlineGlyphImageCache.Rendered? {
        let key = MarkdownInlineGlyphImageCache.Key.emoji(emoji: emoji, pointSize: pointSize)
        if let cached = inlineGlyphImageCache.rendering(for: key) {
            return cached
        }
        let factory = MarkdownEmojiAttachment(emoji: emoji, pointSize: pointSize)
        guard let image = factory.image else { return nil }
        let rendering = MarkdownInlineGlyphImageCache.Rendered(
            image: image,
            drawSize: factory.bounds.size,
            baselineOffset: factory.bounds.origin.y
        )
        inlineGlyphImageCache.insert(rendering, for: key)
        return rendering
    }

    /// The baked ruby (furigana) glyph for `base`/`reading` at `pointSize` in
    /// `color`, reusing the cached result when unchanged. Building a
    /// `MarkdownRubyAttachment` lays out the base text with the reading centered
    /// above it and rasterizes it; caching makes a repeat render a dictionary
    /// lookup. Returns nil when the glyph does not bake to an image.
    func cachedRubyRendering(
        base: String,
        reading: String,
        pointSize: CGFloat,
        color: PlatformColor
    ) -> MarkdownInlineGlyphImageCache.Rendered? {
        let key = MarkdownInlineGlyphImageCache.Key.ruby(
            base: base,
            reading: reading,
            pointSize: pointSize,
            color: color
        )
        if let cached = inlineGlyphImageCache.rendering(for: key) {
            return cached
        }
        let factory = MarkdownRubyAttachment(base: base, reading: reading, pointSize: pointSize, color: color)
        guard let image = factory.image else { return nil }
        let rendering = MarkdownInlineGlyphImageCache.Rendered(
            image: image,
            drawSize: factory.drawSize,
            baselineOffset: factory.baselineOffset
        )
        inlineGlyphImageCache.insert(rendering, for: key)
        return rendering
    }
}
