import MarkdownCore
import PlatformKit

extension MarkdownAttributeRenderer {
    func systemFont(
        ofSize size: CGFloat,
        weight: PlatformFont.Weight = .regular,
        traits: PlatformFontTraits = []
    ) -> PlatformFont {
        bodyFont(ofSize: size, weight: weight, traits: traits)
    }

    /// Body-size emphasis uses the theme's semibold/italic fonts. Emphasis
    /// inside a heading merges traits onto its existing font, preserving the
    /// heading's size and weight.
    func applyEmphasisFamilyFont(
        to attributed: NSMutableAttributedString,
        range: NSRange,
        traits: PlatformFontTraits
    ) {
        let bodySize = CGFloat(settings.bodyFontSize)
        attributed.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
            if let existing = value as? PlatformFont, abs(existing.pointSize - bodySize) > 0.01 {
                let merged = existing.applying(traits)
                if merged != existing {
                    attributed.addAttribute(.font, value: merged, range: subRange)
                }
            } else {
                attributed.addAttribute(.font, value: bodyEmphasisFont(traits: traits), range: subRange)
            }
        }
        if traits.contains(.italic) { SyntheticItalic.apply(to: attributed, range: range) }
    }

    private func bodyEmphasisFont(traits: PlatformFontTraits) -> PlatformFont {
        let size = CGFloat(settings.bodyFontSize)
        if traits.contains(.bold), traits.contains(.italic) {
            return systemFont(ofSize: size, weight: .semibold, traits: .italic)
        }
        if traits.contains(.bold) {
            return systemFont(ofSize: size, weight: .semibold)
        }
        return systemFont(ofSize: size, traits: .italic)
    }
}
