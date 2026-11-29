import CoreGraphics
import PlatformKit
import MarkdownCore

/// Heading point sizes scaled relative to the body font size, so the heading
/// hierarchy holds at every zoom level instead of being pinned to fixed
/// constants (which let a larger body size overtake H2–H6).
///
/// The per-level ratios reproduce the established default sizes exactly at the
/// default body size of 17 (H1 32, H2 26, H3 21, H4 18, H5 16, H6 14) and track
/// a compact heading scale, where H5/H6 sit just below body and are
/// distinguished by weight and color rather than size. Levels outside 1...6
/// fall back to the H6 ratio.
public enum MarkdownHeadingScale {
    private static let ratios: [Int: CGFloat] = [
        1: 32.0 / 17.0,
        2: 26.0 / 17.0,
        3: 21.0 / 17.0,
        4: 18.0 / 17.0,
        5: 16.0 / 17.0,
        6: 14.0 / 17.0
    ]

    public static func fontSize(forLevel level: Int, bodyFontSize: Double) -> CGFloat {
        let ratio = ratios[level] ?? ratios[6]!
        return (CGFloat(bodyFontSize) * ratio).rounded()
    }
}
