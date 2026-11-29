#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics

/// Offscreen image rasterization, unified across AppKit and UIKit. The renderer's
/// glyph/math/icon bakers draw into an image; macOS does this with
/// `NSImage.lockFocusFlipped`, iOS with `UIGraphicsImageRenderer`. Both present a
/// top-left-origin, y-down `CGContext` that is also installed as the *current*
/// graphics context, so ambient drawing (`NSAttributedString.draw(at:)`,
/// `NSLayoutManager.drawGlyphs`, `PlatformBezierPath.stroke()`) renders correctly
/// on either platform. Use `CGContext` for fills/strokes and the ambient context
/// for text, and the drawing body stays identical across platforms.
public enum PlatformGraphics {
    public static func image(
        size: CGSize,
        scale: CGFloat = 0,
        opaque: Bool = false,
        _ body: (CGContext) -> Void
    ) -> PlatformImage {
        let pixelSize = CGSize(width: max(1, size.width), height: max(1, size.height))
        #if canImport(AppKit)
        let image = NSImage(size: pixelSize)
        image.lockFocusFlipped(true)
        if let cg = NSGraphicsContext.current?.cgContext {
            body(cg)
        }
        image.unlockFocus()
        return image
        #else
        let format = UIGraphicsImageRendererFormat.preferred()
        if scale > 0 { format.scale = scale }
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { ctx in
            body(ctx.cgContext)
        }
        #endif
    }
}
