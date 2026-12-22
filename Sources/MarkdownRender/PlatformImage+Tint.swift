import MarkdownCore
import PlatformKit

public extension PlatformImage {
    /// A copy with every visible pixel in `color`. Symbols such as checkboxes
    /// and callout icons are drawn once and take the color of the theme.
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
