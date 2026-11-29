import PlatformKit
import MarkdownCore

/// LRU cache of rendered block-math (`$$…$$`) images keyed by `MathImageCacheKey`
/// (the LaTeX body, point size, and text color). `BlockMathRenderer.layout` is
/// expensive — native AppKit glyph composition or a synchronous JavaScriptCore
/// MathJax SVG render plus rasterization — and ran on every concealed equation
/// of every full render and on every render while the caret sat in an equation.
/// Caching makes a repeat render of an unchanged equation (resize settle, caret
/// move within the block, an edit elsewhere) a dictionary lookup.
public final class MarkdownBlockMathImageCache {
    public typealias Key = MathImageCacheKey

    private let storage: LRUCache<Key, PlatformImage>

    public init(capacity: Int = 128) {
        self.storage = LRUCache(capacity: capacity)
    }

    public func image(for key: Key) -> PlatformImage? {
        storage.value(forKey: key)
    }

    public func insert(_ image: PlatformImage, for key: Key) {
        storage.insert(image, forKey: key)
    }

    /// Drops every cached image. The key packs the resolved text color, so a
    /// theme switch re-keys on its own; this is the belt-and-braces clear used on
    /// a light/dark appearance toggle, where the dynamic system text color's
    /// resolution against the ambient drawing appearance at key-build time is not
    /// guaranteed to match the new appearance. Forces a clean re-raster.
    public func removeAll() {
        storage.removeAll()
    }
}
