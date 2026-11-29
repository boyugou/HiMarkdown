import PlatformKit
import MarkdownCore

/// LRU cache of rendered inline-math (`$…$`) glyphs keyed by `MathImageCacheKey`
/// (the LaTeX body, point size, and text color). Building a
/// `MarkdownInlineMathAttachment` is expensive — a synchronous JavaScriptCore
/// MathJax SVG render plus rasterize for rich layout, or an offscreen
/// `NSLayoutManager` layout + bitmap bake for the native-Unicode path — and ran
/// for every concealed inline equation on every full render and on every render
/// while the caret sat in the equation's paragraph. Caching makes a math-dense
/// document's repeat renders (appearance toggle, font-zoom, resize settle,
/// keystroke) dictionary lookups.
///
/// Stores the baked image together with the draw size and baseline offset the
/// inline-image-glyph overlay needs, so a hit reconstructs the full placement
/// without touching the attachment factory.
public final class MarkdownInlineMathImageCache {
    public struct Rendered {
        let image: PlatformImage
        let drawSize: CGSize
        let baselineOffset: CGFloat
    }

    public typealias Key = MathImageCacheKey

    private let storage: LRUCache<Key, Rendered>

    public init(capacity: Int = 256) {
        self.storage = LRUCache(capacity: capacity)
    }

    public func rendering(for key: Key) -> Rendered? {
        storage.value(forKey: key)
    }

    public func insert(_ rendering: Rendered, for key: Key) {
        storage.insert(rendering, forKey: key)
    }

    /// Drops every cached glyph. The key packs the resolved text color, so a
    /// theme switch re-keys on its own; this is the belt-and-braces clear used on
    /// a light/dark appearance toggle, matching the block-math cache.
    public func removeAll() {
        storage.removeAll()
    }
}
