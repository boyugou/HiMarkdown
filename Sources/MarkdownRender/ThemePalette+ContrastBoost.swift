import PlatformKit

extension ThemePalette {
    static let mutedContrastBoostTokens: [ThemeColorToken] = [.secondaryText, .syntaxComment]
    static let accentContrastBoostTokens: [ThemeColorToken] = [.accent, .link]

    /// Pulls the muted tokens toward `text` (increasing their contrast against
    /// the background) and saturates the accent tokens, leaving every other
    /// token untouched — see `ThemePalette.init(theme:contrastBoost:)`.
    static func applyingContrastBoost(
        to map: [ThemeColorToken: PlatformColor], semanticTokens: Set<ThemeColorToken>
    ) -> [ThemeColorToken: PlatformColor] {
        var boosted = map
        if let primaryText = map[.text] {
            for token in mutedContrastBoostTokens {
                if let color = map[token] {
                    boosted[token] = adjustedColor(
                        adaptive: semanticTokens.contains(token) || semanticTokens
                            .contains(.text)
                    ) {
                        color.mixed(toward: primaryText, fraction: 0.5)
                    }
                }
            }
        }
        for token in accentContrastBoostTokens {
            if let color = map[token] {
                boosted[token] = adjustedColor(adaptive: semanticTokens.contains(token)) {
                    color.saturated(by: 1.3)
                }
            }
        }
        return boosted
    }

    /// Fixed theme colors can be blended once. A semantic color needs the
    /// appearance of the view that is currently drawing it.
    private static func adjustedColor(
        adaptive: Bool,
        resolve: @escaping @Sendable () -> PlatformColor
    ) -> PlatformColor {
        guard adaptive else { return resolve() }
        #if canImport(AppKit)
        return PlatformColor(name: nil) { appearance in
            var color = PlatformColor.clear
            appearance.performAsCurrentDrawingAppearance { color = resolve() }
            return color
        }
        #else
        return PlatformColor { traits in
            var color = PlatformColor.clear
            traits.performAsCurrent { color = resolve() }
            return color
        }
        #endif
    }
}
