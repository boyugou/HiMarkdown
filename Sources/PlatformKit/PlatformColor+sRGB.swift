#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics

public extension PlatformColor {
    /// Constructs a color in the sRGB color space from 0...1 components, the
    /// same space the renderer's image caches key on. `NSColor` and `UIColor`
    /// spell this differently; this unifies the call site.
    static func srgb(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) -> PlatformColor {
        #if canImport(AppKit)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    /// The receiver's sRGB-resolved 0...1 components `(r, g, b, a)`, for hashing
    /// a color into a cache key independent of its originating color space. A
    /// dynamic/system color resolves against the current drawing appearance.
    var srgbComponents: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        #if canImport(AppKit)
        let resolved = usingColorSpace(.sRGB) ?? self
        return (resolved.redComponent, resolved.greenComponent, resolved.blueComponent, resolved.alphaComponent)
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
        #endif
    }

    /// A neutral gray. macOS uses the calibrated white space (matching prior
    /// NSColor usage); iOS uses the device white space.
    static func gray(white: CGFloat, alpha: CGFloat = 1) -> PlatformColor {
        #if canImport(AppKit)
        return NSColor(calibratedWhite: white, alpha: alpha)
        #else
        return UIColor(white: white, alpha: alpha)
        #endif
    }

    /// The components packed into a single `UInt32` (`0xRRGGBBAA`), the form the
    /// math/image caches use as part of their key.
    var packedRGBA: UInt32 {
        let c = srgbComponents
        func channel(_ value: CGFloat) -> UInt32 { UInt32((max(0, min(1, value)) * 255).rounded()) }
        return channel(c.red) << 24 | channel(c.green) << 16 | channel(c.blue) << 8 | channel(c.alpha)
    }
}
