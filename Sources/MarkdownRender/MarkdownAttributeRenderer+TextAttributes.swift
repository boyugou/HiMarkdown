import PlatformKit
import MarkdownCore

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

    func styleMarkup(in attributed: NSMutableAttributedString, range: NSRange?, visibility: MarkupVisibility) {
        guard let range, range.location != NSNotFound, range.length > 0 else { return }
        switch visibility {
        case .revealed:
            attributed.addAttributes([.foregroundColor: settings.palette.color(.secondaryText)], range: range)
        case .concealed:
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: MarkdownAttributeRenderer.concealedMarkupFontSize)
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
            // The System theme follows the OS appearance, so the highlight alpha
            // must too — a fixed light alpha (0.8) left `==mark==` over-bright in
            // dark mode. Resolve the alpha per appearance like the other dynamic
            // theme colors.
            return PlatformColor.dynamic { isDark in
                base.withAlphaComponent(isDark ? 0.38 : 0.8)
            }
        }
    }
}
