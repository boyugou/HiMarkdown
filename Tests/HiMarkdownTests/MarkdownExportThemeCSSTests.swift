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
