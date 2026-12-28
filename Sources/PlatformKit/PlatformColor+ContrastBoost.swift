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

    /// The color with less strength: `fraction` of the way to whatever is behind it. Unlike
    /// `withAlphaComponent` this keeps the transparency that the color already has, so the result
    /// is never stronger than the color.
    func faded(by fraction: CGFloat) -> PlatformColor {
        let strength = 1 - max(0, min(1, fraction))
        #if canImport(AppKit)
        guard type != .componentBased else { return withAlphaComponent(alphaComponent * strength) }
        return NSColor(name: nil) { appearance in
            var color = self
            appearance.performAsCurrentDrawingAppearance {
                let own = self.srgbComponents
                color = .srgb(red: own.red, green: own.green, blue: own.blue, alpha: own.alpha * strength)
            }
            return color
        }
        #else
        return UIColor { traits in
            let own = self.resolvedColor(with: traits)
            return own.withAlphaComponent(own.srgbComponents.alpha * strength)
        }
        #endif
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
