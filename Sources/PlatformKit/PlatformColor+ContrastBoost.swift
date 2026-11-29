#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics

public extension PlatformColor {
    /// Blends the receiver toward `target` in sRGB space. `fraction` is
    /// clamped to `0...1` (0 = the receiver unchanged, 1 = `target`).
    func mixed(toward target: PlatformColor, fraction: CGFloat) -> PlatformColor {
        let from = srgbComponents
        let to = target.srgbComponents
        let t = max(0, min(1, fraction))
        return .srgb(
            red: from.red + (to.red - from.red) * t,
            green: from.green + (to.green - from.green) * t,
            blue: from.blue + (to.blue - from.blue) * t,
            alpha: from.alpha + (to.alpha - from.alpha) * t
        )
    }

    /// Pulls each channel away from the receiver's own perceived gray value by
    /// `factor` (1 = unchanged, >1 = more saturated), clamped back into the
    /// valid sRGB range. Avoids an HSB round-trip — `NSColor`/`UIColor` expose
    /// that differently per platform, while this only needs `srgbComponents`.
    func saturated(by factor: CGFloat) -> PlatformColor {
        let c = srgbComponents
        let gray = 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue
        func boosted(_ channel: CGFloat) -> CGFloat {
            max(0, min(1, gray + (channel - gray) * factor))
        }
        return .srgb(red: boosted(c.red), green: boosted(c.green), blue: boosted(c.blue), alpha: c.alpha)
    }
}
