import CoreGraphics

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
    public static func fontSize(forLevel level: Int, bodyFontSize: Double) -> CGFloat {
        let baseSize: CGFloat = switch level {
        case 1: 32
        case 2: 26
        case 3: 21
        case 4: 18
        case 5: 16
        default: 14
        }
        return (CGFloat(bodyFontSize) * (baseSize / 17)).rounded()
    }
}
