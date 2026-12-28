import Foundation
import MarkdownCore
import PlatformKit

extension EditorTheme {
    // The final byte is a persisted identifier, independent of the menu order.
    static func builtInID(_ code: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, code))
    }
}

public extension EditorTheme {
    /// The default theme: specifies no colors, so every token resolves to its
    /// system semantic default — identical to the pre-theming appearance and
    /// adapting to light/dark automatically.
    static let system = EditorTheme(
        id: builtInID(1),
        name: "System",
        isBuiltIn: true
    )

    /// Daylight — the primary light base theme, with a bright code-forward
    /// palette (foreground `#1F2328`, link `#0969da`, code surface `#f6f8fa`,
    /// and a crisp set of syntax-highlight hues). Forces light.
    static let daylight = EditorTheme(
        id: builtInID(6),
        name: "Daylight",
        isBuiltIn: true,
        prefersDarkAppearance: false,
        // Prose in the system UI sans and code in Menlo (which ships and
        // resolves) gives the code surface a crisp monospaced identity distinct
        // from the System theme.
        codeFontName: "Menlo",
        colors: [
            ThemeColorToken.background.rawValue: "#FFFFFF",
            ThemeColorToken.text.rawValue: "#1F2328",
            ThemeColorToken.heading.rawValue: "#1F2328",
            ThemeColorToken.secondaryText.rawValue: "#656D76",
            ThemeColorToken.accent.rawValue: "#0969DA",
            ThemeColorToken.link.rawValue: "#0969DA",
            ThemeColorToken.codeBackground.rawValue: "#F6F8FA",
            ThemeColorToken.codeText.rawValue: "#1F2328",
            ThemeColorToken.mathSource.rawValue: "#62686E",
            ThemeColorToken.highlight.rawValue: "#FFE34D",
            ThemeColorToken.syntaxKeyword.rawValue: "#CF222E",
            ThemeColorToken.syntaxString.rawValue: "#0A3069",
            ThemeColorToken.syntaxNumber.rawValue: "#0550AE",
            ThemeColorToken.syntaxComment.rawValue: "#6A737D",
            ThemeColorToken.syntaxType.rawValue: "#953800",
            ThemeColorToken.syntaxAttribute.rawValue: "#8250DF",
        ]
    )

    /// Midnight — the primary dark base theme, with a deep code-forward palette
    /// (canvas `#0D1117`, foreground `#E6EDF3`, link `#2F81F7`, code surface
    /// `#161B22`, and a matching set of dark syntax hues).
    static let midnight = EditorTheme(
        id: builtInID(7),
        name: "Midnight",
        isBuiltIn: true,
        prefersDarkAppearance: true,
        codeFontName: "Menlo",
        colors: [
            ThemeColorToken.background.rawValue: "#0D1117",
            ThemeColorToken.text.rawValue: "#E6EDF3",
            ThemeColorToken.heading.rawValue: "#E6EDF3",
            ThemeColorToken.secondaryText.rawValue: "#8B949E",
            ThemeColorToken.accent.rawValue: "#2F81F7",
            ThemeColorToken.link.rawValue: "#2F81F7",
            ThemeColorToken.codeBackground.rawValue: "#161B22",
            ThemeColorToken.codeText.rawValue: "#E6EDF3",
            ThemeColorToken.mathSource.rawValue: "#B0B6BC",
            ThemeColorToken.highlight.rawValue: "#E3B341",
            ThemeColorToken.syntaxKeyword.rawValue: "#FF7B72",
            ThemeColorToken.syntaxString.rawValue: "#A5D6FF",
            ThemeColorToken.syntaxNumber.rawValue: "#79C0FF",
            ThemeColorToken.syntaxComment.rawValue: "#8B949E",
            ThemeColorToken.syntaxType.rawValue: "#FFA657",
            ThemeColorToken.syntaxAttribute.rawValue: "#79C0FF",
        ]
    )

    /// A warm paper theme for long-form reading. Forces light. The syntax tokens
    /// are an earthy set derived from the paper/brown base (rather than the candy
    /// system colors) so code blocks stay in the warm key; headings, body, and
    /// highlight are tuned to the paper tone.
    static let sepia = EditorTheme(
        id: builtInID(2),
        name: "Sepia",
        isBuiltIn: true,
        prefersDarkAppearance: false,
        // A serif reading face gives the paper theme a distinct book-like
        // typographic identity, paired with a typewriter monospace for code.
        // Both ship on macOS; the renderer falls back to the system fonts if
        // either is ever unavailable.
        bodyFontName: "Iowan Old Style",
        codeFontName: "Courier New",
        colors: [
            ThemeColorToken.background.rawValue: "#F4ECD8",
            ThemeColorToken.text.rawValue: "#5B4636",
            ThemeColorToken.heading.rawValue: "#3A2C1F",
            ThemeColorToken.secondaryText.rawValue: "#70624F",
            ThemeColorToken.accent.rawValue: "#6E3D14",
            ThemeColorToken.link.rawValue: "#6E3D14",
            ThemeColorToken.codeBackground.rawValue: "#EAE0C9",
            ThemeColorToken.codeText.rawValue: "#5B4636",
            ThemeColorToken.mathSource.rawValue: "#796857",
            ThemeColorToken.highlight.rawValue: "#D9B44A",
            ThemeColorToken.syntaxKeyword.rawValue: "#8A4B2F",   // burnt sienna
            ThemeColorToken.syntaxString.rawValue: "#5A6938",    // olive
            ThemeColorToken.syntaxNumber.rawValue: "#945322",    // rust
            ThemeColorToken.syntaxComment.rawValue: "#71624D",   // muted tan
            ThemeColorToken.syntaxType.rawValue: "#7A5C2E",      // dark gold
            ThemeColorToken.syntaxAttribute.rawValue: "#7A4B5A", // muted mauve
        ]
    )

    /// Solstice Light — a warm paper ground with teal-gray text and an accent
    /// palette (blue, green, cyan, magenta, yellow, violet) tuned for long
    /// reading sessions.
    static let solsticeLight = EditorTheme(
        id: builtInID(3),
        name: "Solstice Light",
        isBuiltIn: true,
        prefersDarkAppearance: false,
        // A terminal-heritage monospace face: Monaco, the classic Mac console font.
        codeFontName: "Monaco",
        colors: solsticeColors(
            background: "#FDF6E3", body: "#42575F", emphasized: "#32474E",
            secondary: "#5E6B6B", codeBackground: "#EEE8D5", accents: SolsticeAccents(
                blue: "#0376BA", green: "#606F04", cyan: "#00756E",
                magenta: "#C22274", yellow: "#846404", violet: "#5D60B2"
            )
        )
    )

    /// Solstice Dark — the same accent hues on a deep teal ground.
    static let solsticeDark = EditorTheme(
        id: builtInID(4),
        name: "Solstice Dark",
        isBuiltIn: true,
        prefersDarkAppearance: true,
        codeFontName: "Monaco",
        colors: solsticeColors(
            background: "#002B36", body: "#A3B5B7", emphasized: "#BDCCCC",
            secondary: "#859CA3", codeBackground: "#073642", accents: SolsticeAccents(
                blue: "#3193DB", green: "#8DA218", cyan: "#35A99F",
                magenta: "#FC5EA5", yellow: "#BE9218", violet: "#8A91E7"
            )
        )
    )

    /// The same six hues in both variants, each as light or as dark as its ground needs.
    private struct SolsticeAccents {
        let blue, green, cyan, magenta, yellow, violet: String
    }

    private static func solsticeColors(
        background: String, body: String, emphasized: String,
        secondary: String, codeBackground: String, accents: SolsticeAccents
    ) -> [String: String] {
        [
            ThemeColorToken.background.rawValue: background,
            ThemeColorToken.text.rawValue: body,
            ThemeColorToken.heading.rawValue: emphasized,
            ThemeColorToken.secondaryText.rawValue: secondary,
            ThemeColorToken.accent.rawValue: accents.blue,
            ThemeColorToken.link.rawValue: accents.blue,
            ThemeColorToken.codeBackground.rawValue: codeBackground,
            ThemeColorToken.codeText.rawValue: body,
            ThemeColorToken.mathSource.rawValue: secondary,
            ThemeColorToken.highlight.rawValue: "#B58900", // yellow
            ThemeColorToken.syntaxKeyword.rawValue: accents.green,
            ThemeColorToken.syntaxString.rawValue: accents.cyan,
            ThemeColorToken.syntaxNumber.rawValue: accents.magenta,
            ThemeColorToken.syntaxComment.rawValue: secondary,
            ThemeColorToken.syntaxType.rawValue: accents.yellow,
            ThemeColorToken.syntaxAttribute.rawValue: accents.violet,
        ]
    }

    /// A deliberate accessibility theme: black on white with every foreground
    /// (body, heading, syntax) chosen to clear WCAG AAA (7:1) against the white
    /// ground. Forces light. Verified by `BuiltInThemeContrastTests`.
    static let highContrast = EditorTheme(
        id: builtInID(5),
        name: "High Contrast",
        isBuiltIn: true,
        prefersDarkAppearance: false,
        colors: [
            ThemeColorToken.background.rawValue: "#FFFFFF",
            ThemeColorToken.text.rawValue: "#000000",
            ThemeColorToken.heading.rawValue: "#000000",
            ThemeColorToken.secondaryText.rawValue: "#2A2A2A",
            ThemeColorToken.accent.rawValue: "#0000CC",
            ThemeColorToken.link.rawValue: "#0000CC",
            ThemeColorToken.codeBackground.rawValue: "#EAEAEA",
            ThemeColorToken.codeText.rawValue: "#000000",
            ThemeColorToken.mathSource.rawValue: "#000000",
            ThemeColorToken.highlight.rawValue: "#FFE600",
            ThemeColorToken.syntaxKeyword.rawValue: "#0000CC",
            ThemeColorToken.syntaxString.rawValue: "#006400",
            ThemeColorToken.syntaxNumber.rawValue: "#8B0000",
            ThemeColorToken.syntaxComment.rawValue: "#424242",
            ThemeColorToken.syntaxType.rawValue: "#6A1B9A",
            ThemeColorToken.syntaxAttribute.rawValue: "#00568D",
        ]
    )

    /// Built-in themes shown ahead of user themes. Daylight/Midnight lead as
    /// the primary base themes. `dusk` / `typewriter` / `highContrastDark` live
    /// in `EditorTheme+BuiltInsExtended.swift` (line-count split).
    static let builtInThemes: [EditorTheme] = [
        .daylight, .midnight, .system, .dusk, .glacier, .typewriter,
        .sepia, .solsticeLight, .solsticeDark, .highContrast, .highContrastDark,
    ]
}
