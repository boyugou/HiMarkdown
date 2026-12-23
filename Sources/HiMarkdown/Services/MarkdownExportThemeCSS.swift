import AppKit
import MarkdownCore
import MarkdownExport
import MarkdownRender

/// Builds a CSS override block from the active editor theme so exports show the
/// colors of the editor rather than those of the base stylesheet.
///
/// The override is appended after the base stylesheet (and after its
/// `@media print` block), so it wins for both screen and print/PDF rendering.
/// It mirrors every color-bearing element the base sheet's dark-mode block
/// already covers, plus the base text/background, so no element is left with a
/// stale light-on-light (or dark-on-dark) color.
enum MarkdownExportThemeCSS {
    enum Destination {
        /// A web page. When the theme follows the system, so does the page, on the
        /// system of whoever reads it.
        case page
        /// A picture of what the editor shows now.
        case picture
        /// Paper and PDF. A theme that follows the system is light here: a dark one
        /// would print a black box inside white margins.
        case paper
    }

    /// The user's custom export CSS, with the theme override prepended when the
    /// preference is on (so the user's rules still win as the last word).
    @MainActor
    static func combinedCustomCSS(defaults: UserDefaults = .standard, for destination: Destination) -> String {
        let user = EditorPreferences.customExportCSS(in: defaults)
        guard EditorPreferences.exportMatchesEditorAppearance(in: defaults) else { return user }
        let store = ThemeStore(defaults: defaults)
        func themeCSS(systemIsDark: Bool) -> String {
            css(for: ThemePalette(theme: store.activeTheme(systemIsDark: systemIsDark)), systemIsDark: systemIsDark)
        }
        let theme: String
        switch destination {
        case .page where store.autoByAppearance || store.selectedTheme().prefersDarkAppearance == nil:
            theme = """
            \(themeCSS(systemIsDark: false))
            @media screen and (prefers-color-scheme: dark) {
            \(themeCSS(systemIsDark: true))
            \(MarkdownHTMLExporter.diagramOnDarkCSS)
            }
            """
        case .page, .paper:
            theme = themeCSS(systemIsDark: false)
        case .picture:
            theme = themeCSS(systemIsDark: NSApp?.effectiveAppearance.isDark ?? false)
        }
        return [theme, user].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The look of the diagrams in that page. A diagram has one set of colors, so in a page that follows
    /// the system of its reader the diagrams stay light and get a light panel in the dark.
    @MainActor
    static func diagramLook(defaults: UserDefaults = .standard, for destination: Destination) -> DiagramLook {
        guard EditorPreferences.exportMatchesEditorAppearance(in: defaults) else { return .paper }
        let systemIsDark = destination == .picture && NSApp?.effectiveAppearance.isDark ?? false
        let palette = ThemePalette(theme: ThemeStore(defaults: defaults).activeTheme(systemIsDark: systemIsDark))
        var look = DiagramLook.paper
        NSAppearance(named: palette.theme.prefersDarkAppearance ?? systemIsDark ? .darkAqua : .aqua)?
            .performAsCurrentDrawingAppearance { look = DiagramLook(palette: palette, bodyFontSize: 16) }
        return look
    }

    /// CSS color overrides derived from `palette`. `systemIsDark` decides for the
    /// colors that a theme leaves to the system.
    static func css(for palette: ThemePalette, systemIsDark: Bool = false) -> String {
        let isDark = palette.theme.prefersDarkAppearance ?? systemIsDark
        var css = ""
        NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            css = rules(for: palette, isDark: isDark)
        }
        return css
    }

    /// The strength of each line is the one the editor draws it with.
    private static func rules(for palette: ThemePalette, isDark: Bool) -> String {
        func hex(_ token: ThemeColorToken) -> String { ThemeColor.hex(from: palette.color(token)) }
        // Opaque, because the lines of neighboring cells are drawn over each other.
        func line(_ strength: CGFloat) -> String {
            let (ink, page) = (palette.color(.secondaryText).srgbComponents, palette.color(.background).srgbComponents)
            func mix(_ ink: CGFloat, _ page: CGFloat) -> CGFloat { ink * strength + page * (1 - strength) }
            return ThemeColor.hex(from: .srgb(
                red: mix(ink.red, page.red), green: mix(ink.green, page.green), blue: mix(ink.blue, page.blue), alpha: 1
            ))
        }
        let alerts = MarkdownBlock.AlertKind.allCases.map { kind in
            let accent = MarkdownAttributeRenderer.alertAccent(for: kind, prefersDark: isDark)
            let title = MarkdownAttributeRenderer.alertTitleColor(for: kind, prefersDark: isDark)
            let tint = accent.withAlphaComponent(ThemePalette.calloutFillAlpha)
            return """
            blockquote.alert-\(kind.rawValue) { border-inline-start-color: \(ThemeColor.hex(from: accent)); background: \(ThemeColor.hex(from: tint)); }
            blockquote.alert-\(kind.rawValue)::before { color: \(ThemeColor.hex(from: title)); }
            """
        }
        return """
        :root { color-scheme: \(isDark ? "dark" : "light"); }
        body { color: \(hex(.text)); background: \(hex(.background)); }
        h1, h2, h3, h4, h5, h6 { color: \(hex(.heading)); }
        a { color: \(hex(.link)); }
        code { background: \(ThemeColor.hex(from: palette.inlineCodeFill)); color: \(hex(.codeText)); }
        pre { background: \(hex(.codeBackground)); border: 1px solid \(line(isDark ? 0.22 : 0.18)); }
        pre.mermaid { border: 0; }
        pre code { color: \(hex(.codeText)); background: transparent; }
        blockquote { color: \(hex(.text)); border-inline-start-color: \(line(0.5)); }
        li::marker { color: \(hex(.secondaryText)); }
        dt { color: \(hex(.text)); }
        dd { color: \(hex(.text)); }
        th { background: \(hex(.codeBackground)); color: \(hex(.text)); }
        tbody tr:nth-child(even) td { background: \(ThemeColor.hex(from: palette.tableStripeFill)); }
        th, td { border-color: \(line(0.3)); }
        hr { border-top-color: \(line(0.4)); }
        mark { background: \(hex(.highlight)); color: \(hex(.text)); }
        .hashtag { color: \(hex(.accent)); }
        .hl-keyword { color: \(hex(.syntaxKeyword)); }
        .hl-string { color: \(hex(.syntaxString)); }
        .hl-number { color: \(hex(.syntaxNumber)); }
        .hl-comment { color: \(hex(.syntaxComment)); }
        .hl-type { color: \(hex(.syntaxType)); }
        .hl-attribute { color: \(hex(.syntaxAttribute)); }
        .footnotes { border-top-color: \(line(0.3)); }
        \(alerts.joined(separator: "\n"))
        .mermaid-svg { background: none; padding: 0; }
        """
    }
}
