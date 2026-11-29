import PlatformKit
import MarkdownCore

public extension PlatformImage {
    /// A copy with every non-transparent pixel recolored to `color`, used to
    /// recolor monochrome math glyphs for the current appearance.
    ///
    /// Math images are rasterized once (when the inline glyph image is built),
    /// baking in whatever color resolved at that moment — black under the
    /// default appearance, leaving math invisible in dark mode. Re-tinting the
    /// monochrome glyphs to the label color resolved for the drawing view's
    /// appearance fixes that and adapts live to appearance changes.
    func tintedToTextColor(_ color: PlatformColor) -> PlatformImage {
        let size = self.size
        #if canImport(AppKit)
        let result = NSImage(size: size)
        result.lockFocus()
        draw(at: .zero, from: CGRect(origin: .zero, size: size), operation: .sourceOver, fraction: 1)
        color.set()
        CGRect(origin: .zero, size: size).fill(using: .sourceAtop)
        result.unlockFocus()
        return result
        #else
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            draw(in: CGRect(origin: .zero, size: size))
            cg.setBlendMode(.sourceAtop)
            cg.setFillColor(color.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
        }
        #endif
    }
}
