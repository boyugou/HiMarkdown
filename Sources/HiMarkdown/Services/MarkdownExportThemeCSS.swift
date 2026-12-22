import AppKit

/// Builds a CSS override block from the active editor theme so HTML/PDF export
/// reflects the colors the editor shows (what-you-see-is-what-you-get) rather
/// than the system-appearance default in the base stylesheet.
///
/// The override is appended after the base stylesheet (and after its
/// `@media print` block), so it wins for both screen and print/PDF rendering.
/// It mirrors every color-bearing element the base sheet's dark-mode block
/// already covers, plus the base text/background, so no element is left with a
/// stale light-on-light (or dark-on-dark) color — nothing renders invisible.
enum MarkdownExportThemeCSS {
    /// The user's custom export CSS, with the theme override prepended when the
    /// preference is on (so the user's rules still win as the last word). A theme
    /// that follows the system is light on paper: a dark one would print a black
    /// box inside white margins.
    @MainActor
    static func combinedCustomCSS(defaults: UserDefaults = .standard, forPaper: Bool = false) -> String {
        let user = EditorPreferences.customExportCSS(in: defaults)
        guard EditorPreferences.exportMatchesEditorAppearance(in: defaults) else { return user }
        let systemIsDark = !forPaper && NSApp?.effectiveAppearance.isDark ?? false
        let theme = ThemeStore(defaults: defaults).activeTheme(systemIsDark: systemIsDark)
        let themeCSS = css(for: ThemePalette(theme: theme))
        return [themeCSS, user].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// CSS color overrides derived from `palette`. Pure function of the palette,
    /// so it is unit-testable without launching the app.
    static func css(for palette: ThemePalette) -> String {
        func hex(_ token: ThemeColorToken) -> String { ThemeColor.hex(from: palette.color(token)) }
        let scheme = (palette.theme.prefersDarkAppearance == true) ? "dark" : "light"
        return """
        :root { color-scheme: \(scheme); }
        body { color: \(hex(.text)); background: \(hex(.background)); }
        h1, h2, h3, h4, h5, h6 { color: \(hex(.heading)); }
        a { color: \(hex(.link)); }
        code { background: \(hex(.codeBackground)); color: \(hex(.codeText)); }
        pre { background: \(hex(.codeBackground)); }
        pre code { color: \(hex(.codeText)); background: transparent; }
        blockquote { color: \(hex(.secondaryText)); border-left-color: \(hex(.secondaryText)); }
        dt { color: \(hex(.text)); }
        dd { color: \(hex(.secondaryText)); }
        th { background: \(hex(.codeBackground)); color: \(hex(.text)); }
        tbody tr:nth-child(even) td { background: \(ThemeColor.hex(from: palette.tableStripeFill)); }
        th, td { border-color: \(hex(.secondaryText)); }
        hr { border-top-color: \(hex(.secondaryText)); }
        mark { background: \(hex(.highlight)); color: \(hex(.text)); }
        .hashtag { color: \(hex(.accent)); }
        .hl-keyword { color: \(hex(.syntaxKeyword)); }
        .hl-string { color: \(hex(.syntaxString)); }
        .hl-number { color: \(hex(.syntaxNumber)); }
        .hl-comment { color: \(hex(.syntaxComment)); }
        .hl-type { color: \(hex(.syntaxType)); }
        .hl-attribute { color: \(hex(.syntaxAttribute)); }
        .math.math-block { background: \(hex(.codeBackground)); color: \(hex(.text)); }
        .footnotes { border-top-color: \(hex(.secondaryText)); }
        """
    }
}
