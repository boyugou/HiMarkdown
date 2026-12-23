import PlatformKit

/// Colors of the drawn parts of a page. Each one is a theme color with less strength. The theme
/// colors are opaque, so the page behind them shows through as much as the number says.
public extension ThemePalette {
    /// The bar of a quote: easy to see, and quieter than the text beside it.
    var quoteBar: PlatformColor { color(.secondaryText).withAlphaComponent(0.5) }
    /// A horizontal rule.
    var pageRule: PlatformColor { color(.secondaryText).withAlphaComponent(0.4) }
    /// The surface behind inline code. It lies on the page, on a callout or on a highlighted line.
    var inlineCodeFill: PlatformColor {
        switch theme.prefersDarkAppearance {
        case true?: color(.text).withAlphaComponent(0.13)
        case false?: color(.text).withAlphaComponent(0.07)
        case nil: .dynamic { isDark in .gray(white: isDark ? 1 : 0, alpha: isDark ? 0.13 : 0.07) }
        }
    }

    /// The surface of a callout.
    static let calloutFillAlpha: CGFloat = 0.1
}
