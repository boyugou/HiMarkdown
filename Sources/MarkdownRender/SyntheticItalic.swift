import CoreText
import Foundation
import PlatformKit

/// Emphasis for scripts that have no italic letters.
///
/// The fonts for Chinese, Japanese, Korean, Thai, Hindi, Arabic and many other
/// scripts have no italic, so an italic font alone leaves `*emphasis*` looking
/// like the text around it. Web browsers slant such letters, and so does the
/// editor, which keeps it in agreement with exported HTML.
enum SyntheticItalic {
    /// The slant of a letter, as the tangent of its angle: about 11 degrees,
    /// close to the italic of the system font.
    static let slant: CGFloat = 0.2

    /// Slants the letters of `range` that its italic fonts cannot draw. Call it
    /// after the fonts are in place.
    static func apply(to attributed: NSMutableAttributedString, range: NSRange) {
        let text = attributed.string as NSString
        var upright: [NSRange] = []
        attributed.enumerateAttribute(.font, in: range) { value, run, _ in
            guard let font = value as? PlatformFont else { return }
            upright += uprightRanges(of: text, in: run, font: font as CTFont)
        }
        for range in upright { attributed.addAttribute(.obliqueness, value: slant, range: range) }
    }

    private static func uprightRanges(of text: NSString, in run: NSRange, font: CTFont) -> [NSRange] {
        guard run.length > 0 else { return [] }
        var units = [UniChar](repeating: 0, count: run.length)
        text.getCharacters(&units, range: run)
        let isItalic = (font as PlatformFont).isItalic
        // Every italic font covers what comes before Hebrew, or its substitute
        // is another italic one. That is nearly all emphasis.
        if isItalic, units.allSatisfy({ $0 < 0x0590 }) { return [] }
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)

        var ranges: [NSRange] = []
        var start: Int?
        func close(at end: Int) {
            defer { start = nil }
            guard let first = start else { return }
            let range = NSRange(location: run.location + first, length: end - first)
            let letters = text.substring(with: range) as CFString
            let drawn = CTFontCreateForString(font, letters, CFRange(location: 0, length: CFStringGetLength(letters)))
            if !isItalic || !CTFontGetSymbolicTraits(drawn).contains(.traitItalic) { ranges.append(range) }
        }
        var index = 0
        while index < units.count {
            let pair = index + 1 < units.count && UTF16.isLeadSurrogate(units[index]) && UTF16
                .isTrailSurrogate(units[index + 1])
            let scalar = pair
                ? UTF16.decode(UTF16.EncodedScalar([units[index], units[index + 1]]))
                : UnicodeScalar(units[index]) ?? "\u{FFFD}"
            // A picture stays upright, together with the marks that join pictures.
            // U+FE0F turns the character before it into one.
            let next = index + (pair ? 2 : 1)
            let isPicture = scalar.properties.isEmojiPresentation || scalar.properties.isVariationSelector
                || scalar == "\u{200D}" || (next < units.count && units[next] == 0xFE0F)
            if isPicture || (isItalic && glyphs[index] != 0) {
                close(at: index)
            } else if start == nil, !scalar.properties.isWhitespace {
                start = index
            }
            index = next
        }
        close(at: units.count)
        return ranges
    }
}

extension PlatformFont {
    var isItalic: Bool { CTFontGetSymbolicTraits(self as CTFont).contains(.traitItalic) }
}
