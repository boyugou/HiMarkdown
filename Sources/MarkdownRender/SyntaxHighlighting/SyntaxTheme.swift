import PlatformKit
import MarkdownCore

/// Maps `SyntaxToken.Kind` cases to the colors the renderer applies on top of
/// the default monospaced code-block attributes. Auto mode uses a restrained
/// Markdown/code palette instead of saturated AppKit accent colors so source
/// blocks stay quiet in dark mode.
public struct SyntaxTheme: Sendable {
    public static let `default` = SyntaxTheme()
    private let codeBlockTheme: CodeBlockTheme
    /// When the active color theme explicitly sets a syntax token, that color
    /// overrides the code theme for the matching kind. `nil` (or a theme that
    /// leaves a kind unset) falls back to the code theme's color.
    private let palette: ThemePalette?

    public init(codeBlockTheme: CodeBlockTheme = .auto, palette: ThemePalette? = nil) {
        self.codeBlockTheme = codeBlockTheme
        self.palette = palette
    }

    public func color(for kind: SyntaxToken.Kind) -> PlatformColor {
        if let palette {
            if let token = ThemeColorToken.token(forSyntaxKind: kind),
               palette.theme.hex(for: token) != nil {
                return palette.color(token)
            }
            // A token the custom theme leaves unset: a theme that FORCES an
            // appearance must take it from that appearance, not the OS-dynamic
            // resolver below — otherwise a forced-dark theme shows light-mode
            // syntax colors when the OS is in light mode. A System theme
            // (prefersDarkAppearance == nil) falls through to stay dynamic.
            if let forcedDark = palette.theme.prefersDarkAppearance {
                return forcedDark ? darkColor(for: kind) : lightColor(for: kind)
            }
        }
        switch codeBlockTheme {
        case .light:
            return lightColor(for: kind)
        case .dark:
            return darkColor(for: kind)
        case .auto:
            return systemColor(for: kind)
        }
    }

    private func systemColor(for kind: SyntaxToken.Kind) -> PlatformColor {
        PlatformColor.dynamic { isDark in
            isDark ? darkColor(for: kind) : lightColor(for: kind)
        }
    }

    private func lightColor(for kind: SyntaxToken.Kind) -> PlatformColor {
        switch kind {
        case .keyword: return PlatformColor.srgb(red: 0.690, green: 0.135, blue: 0.460, alpha: 1)
        case .string: return PlatformColor.srgb(red: 0.140, green: 0.455, blue: 0.220, alpha: 1)
        case .number: return PlatformColor.srgb(red: 0.710, green: 0.360, blue: 0.070, alpha: 1)
        case .comment: return PlatformColor.gray(white: 0.46, alpha: 1)
        case .type: return PlatformColor.srgb(red: 0.060, green: 0.430, blue: 0.520, alpha: 1)
        case .attribute: return PlatformColor.srgb(red: 0.410, green: 0.235, blue: 0.670, alpha: 1)
        case .identifier, .punctuation: return PlatformColor.gray(white: 0.13, alpha: 1)
        }
    }

    private func darkColor(for kind: SyntaxToken.Kind) -> PlatformColor {
        switch kind {
        case .keyword: return PlatformColor.srgb(red: 0.957, green: 0.439, blue: 0.404, alpha: 1) // #F47067
        case .string: return PlatformColor.srgb(red: 0.545, green: 0.796, blue: 0.533, alpha: 1) // #8BCB88
        case .number: return PlatformColor.srgb(red: 0.843, green: 0.729, blue: 0.490, alpha: 1) // #D7BA7D
        case .comment: return PlatformColor.srgb(red: 0.545, green: 0.580, blue: 0.620, alpha: 1) // #8B949E
        case .type: return PlatformColor.srgb(red: 0.490, green: 0.812, blue: 1.000, alpha: 1) // #7DCFFF
        case .attribute: return PlatformColor.srgb(red: 0.475, green: 0.753, blue: 1.000, alpha: 1)
        case .identifier, .punctuation: return PlatformColor.gray(white: 0.90, alpha: 1)
        }
    }
}
