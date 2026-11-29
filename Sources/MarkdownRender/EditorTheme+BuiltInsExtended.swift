import Foundation
import PlatformKit
import MarkdownCore

/// Additional built-in themes beyond the primary set in `EditorTheme+BuiltIns`,
/// split out to keep each definitions file under its line ceiling. All are
/// listed in `EditorTheme.builtInThemes`.
public extension EditorTheme {
    /// Dusk — a warm, low-contrast dark for night reading: the cozy counterpart
    /// to Midnight's crisp neutral dark. Warm near-black canvas, soft parchment
    /// text, an amber accent, and a syntax set kept in the warm key.
    static let dusk = EditorTheme(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000008")!,
        name: "Dusk",
        isBuiltIn: true,
        prefersDarkAppearance: true,
        codeFontName: "Menlo",
        colors: [
            ThemeColorToken.background.rawValue: "#1F1B16",
            ThemeColorToken.text.rawValue: "#D8CFC2",
            ThemeColorToken.heading.rawValue: "#EFE6D7",
            ThemeColorToken.secondaryText.rawValue: "#9D907D",
            ThemeColorToken.accent.rawValue: "#E0A458",
            ThemeColorToken.link.rawValue: "#E0A458",
            ThemeColorToken.codeBackground.rawValue: "#2A241D",
            ThemeColorToken.codeText.rawValue: "#D8CFC2",
            ThemeColorToken.mathSource.rawValue: "#B6A892",
            ThemeColorToken.highlight.rawValue: "#7A5326",
            ThemeColorToken.syntaxKeyword.rawValue: "#E2795B",
            ThemeColorToken.syntaxString.rawValue: "#A9B56A",
            ThemeColorToken.syntaxNumber.rawValue: "#E0A458",
            ThemeColorToken.syntaxComment.rawValue: "#8A7E6D",
            ThemeColorToken.syntaxType.rawValue: "#D8A862",
            ThemeColorToken.syntaxAttribute.rawValue: "#C58FB4",
        ]
    )

    /// Typewriter — a drafting theme with a typographic identity: a slab-serif
    /// reading face and a Courier monospace, on a faint paper ground with faded
    /// ink-ribbon accents. Both fonts ship on macOS and iOS; the renderer falls
    /// back to the system fonts if either is unavailable.
    static let typewriter = EditorTheme(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000009")!,
        name: "Typewriter",
        isBuiltIn: true,
        prefersDarkAppearance: false,
        bodyFontName: "American Typewriter",
        codeFontName: "Courier New",
        colors: [
            ThemeColorToken.background.rawValue: "#FAF7F0",
            ThemeColorToken.text.rawValue: "#2B2B2B",
            ThemeColorToken.heading.rawValue: "#1A1A1A",
            ThemeColorToken.secondaryText.rawValue: "#6B6B6B",
            ThemeColorToken.accent.rawValue: "#A33A2A",
            ThemeColorToken.link.rawValue: "#A33A2A",
            ThemeColorToken.codeBackground.rawValue: "#F0EBE0",
            ThemeColorToken.codeText.rawValue: "#2B2B2B",
            ThemeColorToken.mathSource.rawValue: "#5A5A5A",
            ThemeColorToken.highlight.rawValue: "#F2D98C",
            ThemeColorToken.syntaxKeyword.rawValue: "#8A2E22",
            ThemeColorToken.syntaxString.rawValue: "#4A6B3A",
            ThemeColorToken.syntaxNumber.rawValue: "#9C5A2A",
            ThemeColorToken.syntaxComment.rawValue: "#8A8A8A",
            ThemeColorToken.syntaxType.rawValue: "#6A4A8A",
            ThemeColorToken.syntaxAttribute.rawValue: "#2A6B8A",
        ]
    )

    /// Glacier — a cool, crisp dark: a slate-blue canvas with cool light text, an
    /// ice-cyan accent, and a cool-keyed syntax set. The cool counterpart to
    /// Dusk's warm dark and a distinct hue from Midnight's neutral and Solstice
    /// Dark's teal.
    static let glacier = EditorTheme(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!,
        name: "Glacier",
        isBuiltIn: true,
        prefersDarkAppearance: true,
        codeFontName: "Menlo",
        colors: [
            ThemeColorToken.background.rawValue: "#1A2029",
            ThemeColorToken.text.rawValue: "#C8D2DE",
            ThemeColorToken.heading.rawValue: "#E2EAF4",
            ThemeColorToken.secondaryText.rawValue: "#7E8A9C",
            ThemeColorToken.accent.rawValue: "#5BC6DE",
            ThemeColorToken.link.rawValue: "#5BAEE8",
            ThemeColorToken.codeBackground.rawValue: "#232B36",
            ThemeColorToken.codeText.rawValue: "#C8D2DE",
            ThemeColorToken.mathSource.rawValue: "#9AA6B6",
            ThemeColorToken.highlight.rawValue: "#3A5A78",
            ThemeColorToken.syntaxKeyword.rawValue: "#6FB0E8",
            ThemeColorToken.syntaxString.rawValue: "#7FCFB0",
            ThemeColorToken.syntaxNumber.rawValue: "#C9A6E8",
            ThemeColorToken.syntaxComment.rawValue: "#6B7888",
            ThemeColorToken.syntaxType.rawValue: "#5BC6DE",
            ThemeColorToken.syntaxAttribute.rawValue: "#A6B4E8",
        ]
    )

    /// High Contrast Dark — the accessibility dark theme: pure white on black
    /// with every foreground clearing AAA (7:1) for body/heading and AA (4.5:1)
    /// for color-coded syntax. The dark counterpart to High Contrast. Forces
    /// dark; verified by `BuiltInThemeContrastTests`.
    static let highContrastDark = EditorTheme(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!,
        name: "High Contrast Dark",
        isBuiltIn: true,
        prefersDarkAppearance: true,
        colors: [
            ThemeColorToken.background.rawValue: "#000000",
            ThemeColorToken.text.rawValue: "#FFFFFF",
            ThemeColorToken.heading.rawValue: "#FFFFFF",
            ThemeColorToken.secondaryText.rawValue: "#D0D0D0",
            ThemeColorToken.accent.rawValue: "#66B3FF",
            ThemeColorToken.link.rawValue: "#66B3FF",
            ThemeColorToken.codeBackground.rawValue: "#1A1A1A",
            ThemeColorToken.codeText.rawValue: "#FFFFFF",
            ThemeColorToken.mathSource.rawValue: "#E0E0E0",
            ThemeColorToken.highlight.rawValue: "#FFD60A",
            ThemeColorToken.syntaxKeyword.rawValue: "#FF6E6E",
            ThemeColorToken.syntaxString.rawValue: "#6EE06E",
            ThemeColorToken.syntaxNumber.rawValue: "#FFB86E",
            ThemeColorToken.syntaxComment.rawValue: "#A0A0A0",
            ThemeColorToken.syntaxType.rawValue: "#6ED0FF",
            ThemeColorToken.syntaxAttribute.rawValue: "#D6A0FF",
        ]
    )
}
