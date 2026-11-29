import PlatformKit
import MarkdownCore

/// Caches the rasterized, tinted task-list checkbox glyph so it is built once
/// per distinct (checked-state, point size, color) rather than re-rendered on
/// every `draw(_:)`. A document with many checkboxes otherwise re-creates and
/// re-tints an SF Symbol image for each visible checkbox on every scroll or
/// edit frame. The set of distinct keys is tiny — two symbols, the line-height
/// point size, and the theme's text color — so the cache stays small without
/// explicit eviction; a theme or font-size change simply produces new keys.
@MainActor
public enum MarkdownCheckboxImageCache {
    private struct Key: Hashable {
        let isChecked: Bool
        let pointSize: Int
        let packedColor: UInt32
    }

    private static var cache: [Key: PlatformImage] = [:]

    /// The tinted checkbox image for the given state, or `nil` if the SF Symbol
    /// is unavailable. `pointSize` is rounded for the cache key (line heights
    /// vary only by whole points across font sizes), so sub-point differences
    /// reuse the same image.
    public static func image(isChecked: Bool, pointSize: CGFloat, color: PlatformColor) -> PlatformImage? {
        let key = Key(
            isChecked: isChecked,
            pointSize: Int(pointSize.rounded()),
            packedColor: packed(color)
        )
        if let cached = cache[key] { return cached }

        let symbolName = isChecked ? "checkmark.square.fill" : "square"
        guard let symbol = PlatformImage.systemSymbol(symbolName, pointSize: CGFloat(key.pointSize)) else { return nil }
        let tinted = symbol.tintedToTextColor(color)
        cache[key] = tinted
        return tinted
    }

    /// Packs the color into an RGBA key (sRGB-resolved).
    private static func packed(_ color: PlatformColor) -> UInt32 {
        color.packedRGBA
    }
}
