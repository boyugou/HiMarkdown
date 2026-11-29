import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Drops the baked-color image caches so the next render re-rasterizes block
    /// math, table grids, and ruby glyphs in the current appearance's colors.
    /// The table-grid key omits appearance entirely, so without this a light/dark
    /// toggle (which keeps the same renderer instance, unlike a theme switch)
    /// would return the prior appearance's grid raster. Called from the
    /// appearance-change refresh.
    func invalidateBakedColorImageCaches() {
        tableGridImageCache.removeAll()
        blockMathImageCache.removeAll()
        inlineMathImageCache.removeAll()
        // Ruby glyphs bake the resolved text color; emoji do not, but they share
        // this cache, so the whole thing clears on a toggle (an emoji re-bake is
        // cheap and the toggle is rare).
        inlineGlyphImageCache.removeAll()
    }
}
