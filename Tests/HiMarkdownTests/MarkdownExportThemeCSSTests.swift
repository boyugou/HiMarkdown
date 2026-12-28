import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Theme-aware export: the generated override CSS must carry the active theme's
/// colors so exported HTML/PDF matches what the editor shows, and it must cover
/// the base text/background (no invisible text) and override the print block.
final class MarkdownExportThemeCSSTests: XCTestCase {
    func testDarkThemeCSSUsesDarkBackgroundAndDeclaresDarkScheme() {
        let palette = ThemePalette(theme: .midnight)
        let css = MarkdownExportThemeCSS.css(for: palette)

        XCTAssertTrue(css.contains("color-scheme: dark"), "dark theme must declare a dark color-scheme")
        let bg = ThemeColor.hex(from: palette.color(.background))
        let fg = ThemeColor.hex(from: palette.color(.text))
        XCTAssertTrue(css.contains("background: \(bg)"), "body background must be the theme background \(bg)")
        XCTAssertTrue(css.contains("color: \(fg)"), "body text must be the theme text color \(fg)")
        // A dark theme's background must not be white (the base sheet's default).
        XCTAssertNotEqual(bg.lowercased(), "#ffffff")
    }

    func testLightThemeCSSDeclaresLightScheme() {
        let css = MarkdownExportThemeCSS.css(for: ThemePalette(theme: .daylight))
        XCTAssertTrue(css.contains("color-scheme: light"))
    }

    @MainActor
    func testTableStripesUseTheChosenThemeInPDFExport() throws {
        let source = "| Station | Sample |\n| --- | --- |\n| North pool | 8 |\n| Sand channel | 17 |"
        for theme in [EditorTheme.midnight, .daylight] {
            let palette = ThemePalette(theme: theme)
            let fill = ThemeColor.hex(from: palette.color(.codeBackground).withAlphaComponent(0.45))
            let selector = "tbody tr:nth-child(even) td"
            let html = MarkdownPDFExporter.htmlForExport(
                from: source,
                title: "Survey",
                customCSS: MarkdownExportThemeCSS.css(for: palette)
            )
            let themedRule = try XCTUnwrap(html.range(of: "\(selector) { background: \(fill); }", options: .backwards))
            XCTAssertEqual(html.range(of: selector, options: .backwards)?.lowerBound, themedRule.lowerBound)
        }
    }

    /// Whoever opens the page may use another appearance than the person who made it.
    @MainActor
    func testAPageFollowsTheSystemOfItsReaderWhenTheThemeDoes() throws {
        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: true)
        overridePreference(ThemeStore.autoByAppearanceKey, with: false)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = NSApplication.shared.appearance
            NSApplication.shared.appearance = NSAppearance(named: name)
            defer { NSApplication.shared.appearance = appearance }

            overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.system.id.uuidString)
            let parts = MarkdownExportThemeCSS.combinedCustomCSS(for: .page)
                .components(separatedBy: "@media screen and (prefers-color-scheme: dark) {")
            XCTAssertEqual(parts.count, 2)
            XCTAssertTrue(parts[0].contains("color-scheme: light") && parts[0].contains("background: #FFFFFF;"))
            XCTAssertTrue(try XCTUnwrap(parts.last).contains("color-scheme: dark"))
            XCTAssertFalse(try XCTUnwrap(parts.last).contains("background: #FFFFFF;"))

            overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.midnight.id.uuidString)
            XCTAssertFalse(
                MarkdownExportThemeCSS.combinedCustomCSS(for: .page).contains("@media"),
                "a dark theme stays dark"
            )
        }
    }

    /// A diagram has one set of colors, so on a page that can turn dark it needs a light panel there.
    @MainActor
    func testDiagramsHaveTheColorsOfTheirPage() throws {
        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: true)
        overridePreference(ThemeStore.autoByAppearanceKey, with: false)
        overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.midnight.id.uuidString)
        for destination in [MarkdownExportThemeCSS.Destination.page, .picture, .paper] {
            XCTAssertTrue(MarkdownExportThemeCSS.diagramLook(for: destination).isDark)
            XCTAssertFalse(
                MarkdownExportThemeCSS.combinedCustomCSS(for: destination)
                    .contains(MarkdownHTMLExporter.diagramOnDarkCSS)
            )
        }

        overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.system.id.uuidString)
        XCTAssertFalse(MarkdownExportThemeCSS.diagramLook(for: .page).isDark)
        XCTAssertFalse(MarkdownExportThemeCSS.diagramLook(for: .paper).isDark)
        let parts = MarkdownExportThemeCSS.combinedCustomCSS(for: .page).components(separatedBy: "@media screen")
        XCTAssertFalse(parts[0].contains(MarkdownHTMLExporter.diagramOnDarkCSS))
        XCTAssertTrue(try XCTUnwrap(parts.last).contains(MarkdownHTMLExporter.diagramOnDarkCSS))

        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: false)
        XCTAssertEqual(MarkdownExportThemeCSS.diagramLook(for: .picture), .paper)
    }

    /// The code surface of the System theme has the color of the page.
    func testCodeIsVisibleInEveryTheme() {
        for theme in EditorTheme.builtInThemes {
            for systemIsDark in [false, true] {
                let css = MarkdownExportThemeCSS.css(for: ThemePalette(theme: theme), systemIsDark: systemIsDark)
                let page = css.components(separatedBy: "\n").first { $0.hasPrefix("body ") }
                let code = css.components(separatedBy: "\n").first { $0.hasPrefix("code ") }
                func background(_ rule: String?) -> Substring? {
                    rule
                        .flatMap { $0.range(of: "background: ").map { range in
                            rule![range.upperBound...].prefix { $0 != ";" }
                        } }
                }
                XCTAssertNotNil(background(code))
                XCTAssertNotEqual(background(code), background(page), theme.name)
                XCTAssertTrue(css.contains("border: 1px solid #"), theme.name)
            }
        }
    }

    func testThemeOverrideWinsInExportedHTMLDocument() {
        // Appended via customCSS, the override comes after the base stylesheet
        // (and its @media print block), so the themed body color is present.
        let palette = ThemePalette(theme: .midnight)
        let themeCSS = MarkdownExportThemeCSS.css(for: palette)
        let html = MarkdownHTMLExporter.htmlDocument(from: "# Title\n\nText.", title: "T", customCSS: themeCSS)
        XCTAssertTrue(html.contains("background: \(ThemeColor.hex(from: palette.color(.background)))"))
    }

    func testEveryColorTokenAppearsSoNoElementIsLeftStale() {
        // Mirrors the base sheet's dark-block coverage: each themed token should
        // be emitted, so no element keeps a light-on-light/dark-on-dark color.
        let palette = ThemePalette(theme: .midnight)
        let css = MarkdownExportThemeCSS.css(for: palette)
        for token: ThemeColorToken in [
            .text,
            .background,
            .heading,
            .link,
            .codeBackground,
            .codeText,
            .secondaryText,
            .highlight,
            .accent,
            .syntaxKeyword,
            .syntaxString,
            .syntaxNumber,
            .syntaxComment,
            .syntaxType,
            .syntaxAttribute
        ] {
            XCTAssertTrue(css.contains(ThemeColor.hex(from: palette.color(token))), "missing color for \(token)")
        }
    }
}
