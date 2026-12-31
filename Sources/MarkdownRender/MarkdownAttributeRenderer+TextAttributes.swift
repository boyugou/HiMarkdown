import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Resolves body text at `size`/`weight`/`traits`, honoring the configured font family.
    func bodyFont(
        ofSize size: CGFloat,
        weight: PlatformFont.Weight = .regular,
        traits: PlatformFontTraits = []
    ) -> PlatformFont {
        PlatformFont.resolve(family: settings.bodyFontName, size: size, weight: weight, traits: traits)
    }

    /// Resolves code text at `size`/`weight`, honoring the configured monospace family.
    func codeFont(ofSize size: CGFloat, weight: PlatformFont.Weight = .regular) -> PlatformFont {
        PlatformFont.resolve(family: settings.codeFontName, size: size, weight: weight, monospace: true)
    }

    internal func styleInlineMarkup(
        of span: MarkdownSpan,
        in attributed: NSMutableAttributedString,
        visibility: MarkupVisibility
    ) {
        let opening = visibility == .concealed ? span.concealedOpeningRange : span.openingMarkupRange
        styleMarkup(in: attributed, range: opening, visibility: visibility)
        styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: visibility)
    }

    func styleMarkup(in attributed: NSMutableAttributedString, range: NSRange?, visibility: MarkupVisibility) {
        guard let range, range.location != NSNotFound, range.length > 0 else { return }
        switch visibility {
        case .revealed:
            attributed.addAttributes([.foregroundColor: settings.palette.color(.secondaryText)], range: range)
        case .concealed:
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: MarkdownAttributeRenderer.concealedMarkupFont
            ], range: range)
        }
    }

    func highlightBackgroundColor() -> PlatformColor {
        let base = settings.palette.color(.highlight)
        switch settings.palette.theme.prefersDarkAppearance {
        case true?:
            return base.withAlphaComponent(0.38)
        case false?:
            return base.withAlphaComponent(0.8)
        case nil:
            // The system yellow is stronger than the highlights of the light themes.
            return PlatformColor.dynamic { isDark in
                base.withAlphaComponent(isDark ? 0.38 : 0.5)
            }
        }
    }
}
