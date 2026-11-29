import Foundation
import MarkdownCore
import PlatformKit

/// Parses and serializes theme colors as hex strings (`#RGB`, `#RRGGBB`, or
/// `#RRGGBBAA`, with or without the leading `#`). Colors resolve in the sRGB
/// space so a stored theme renders identically regardless of display profile.
public enum ThemeColor {
    /// Parses `hex` into an sRGB `PlatformColor`, or `nil` when malformed.
    public static func color(fromHex hex: String) -> PlatformColor? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.allSatisfy(\.isHexDigit) else { return nil }

        let expanded: String
        switch s.count {
        case 3: expanded = s.map { "\($0)\($0)" }.joined() + "ff" // #RGB
        case 6: expanded = s + "ff"                                // #RRGGBB
        case 8: expanded = s                                        // #RRGGBBAA
        default: return nil
        }

        guard let value = UInt32(expanded, radix: 16) else { return nil }
        let r = CGFloat((value >> 24) & 0xff) / 255
        let g = CGFloat((value >> 16) & 0xff) / 255
        let b = CGFloat((value >> 8) & 0xff) / 255
        let a = CGFloat(value & 0xff) / 255
        return PlatformColor.srgb(red: r, green: g, blue: b, alpha: a)
    }

    /// Serializes `color` to `#RRGGBB` (or `#RRGGBBAA` when not fully opaque).
    public static func hex(from color: PlatformColor) -> String {
        let c = color.srgbComponents
        // Clamp to 0-255: a wide-gamut (Display P3) color converted to sRGB can
        // land a component outside 0-1, which would format to an out-of-range
        // channel and a malformed hex string. Mirrors PlatformColor.packedRGBA.
        func channel(_ value: CGFloat) -> Int { min(255, max(0, Int((value * 255).rounded()))) }
        let r = channel(c.red)
        let g = channel(c.green)
        let b = channel(c.blue)
        let a = channel(c.alpha)
        if a >= 255 {
            return String(format: "#%02X%02X%02X", r, g, b)
        }
        return String(format: "#%02X%02X%02X%02X", r, g, b, a)
    }
}
