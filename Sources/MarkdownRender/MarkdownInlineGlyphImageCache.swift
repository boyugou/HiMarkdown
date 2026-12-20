import MarkdownCore
import PlatformKit

/// LRU cache of rendered inline non-math glyphs — `:shortcode:` emoji and
/// `<ruby>` furigana — keyed by the pure inputs that determine each bake. Both
/// build an `NSTextAttachment` and rasterize it (an offscreen TextKit layout +
/// bitmap bake) on every full render and on every render while the caret sits in
/// the span's paragraph; caching makes a repeat render of an unchanged glyph
/// (resize settle, caret move, an edit elsewhere, font zoom) a dictionary
/// lookup, the same treatment the inline- and block-math caches give equations.
///
/// Stores the baked image with the draw size and baseline offset the
/// inline-image-glyph overlay needs, so a hit reconstructs the placement without
/// touching the attachment factory.
public final class MarkdownInlineGlyphImageCache {
    public struct Rendered {
        let image: PlatformImage
        let drawSize: CGSize
        let baselineOffset: CGFloat
    }

    /// Emoji bakes are appearance-independent (the glyph carries its own color);
    /// ruby bakes the resolved text color, so its key packs the color and the
    /// cache is cleared on a light/dark appearance toggle.
    public enum Key: Hashable {
        case emoji(emoji: String, pointSizeMilliPoints: Int)
        case ruby(base: String, reading: String, pointSizeMilliPoints: Int, colorRGBA: UInt32)
    }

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

    /// Drops every cached glyph. Ruby keys pack the resolved text color, so this
    /// is the belt-and-braces clear used on a light/dark appearance toggle (which
    /// keeps the same renderer instance, unlike a theme switch).
    public func removeAll() {
        storage.removeAll()
    }
}

public extension MarkdownInlineGlyphImageCache.Key {
    static func emoji(emoji: String, pointSize: CGFloat) -> Self {
        .emoji(emoji: emoji, pointSizeMilliPoints: Int((pointSize * 1000).rounded()))
    }

    static func ruby(base: String, reading: String, pointSize: CGFloat, color: PlatformColor) -> Self {
        .ruby(
            base: base,
            reading: reading,
            pointSizeMilliPoints: Int((pointSize * 1000).rounded()),
            colorRGBA: color.packedRGBA
        )
    }
}
