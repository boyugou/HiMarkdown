import Foundation

/// Pure font-size zoom math for the editor's ⌘+scroll-wheel zoom and keyboard
/// zoom commands. Results are clamped to the editor's supported font-size range
/// so zooming can never push text out of bounds. (Trackpad pinch is a separate
/// canvas magnification — see `MarkdownTextView.magnify(with:)` — not font zoom.)
enum MarkdownFontZoom {
    static let range: ClosedRange<Double> = EditorPreferences.fontSizeRange

    /// New font size after a magnification fraction (the ⌘+scroll-wheel path).
    static func zoomed(_ current: Double, magnification: Double) -> Double {
        clamp(current * (1 + magnification))
    }

    /// Maps a scroll-wheel vertical delta to a magnification fraction for
    /// ⌘+scroll zoom (scroll up zooms in), clamped so one high-velocity event
    /// can't jump the size. Feed the result to `zoomed(_:magnification:)`.
    static func scrollMagnification(deltaY: Double) -> Double {
        min(0.1, max(-0.1, deltaY * 0.003))
    }

    /// New font size after a discrete step (e.g. +1 / -1 for keyboard zoom).
    static func stepped(_ current: Double, by step: Double) -> Double {
        clamp(current + step)
    }

    static func clamp(_ value: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
