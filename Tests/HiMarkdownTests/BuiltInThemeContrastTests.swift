import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Guards built-in theme legibility. A theme with a fixed appearance must set
/// every legibility-critical foreground token (so none falls back to a dynamic
/// system color that assumes the system's appearance — the bug where a dark
/// theme in light mode gave near-black headings on a dark canvas). It then
/// checks each set token clears a minimum contrast against the background, and
/// that the accessibility theme genuinely reaches WCAG AAA.
final class BuiltInThemeContrastTests: XCTestCase {
    /// WCAG relative-luminance contrast ratio between two opaque sRGB colors.
    private func contrastRatio(_ a: NSColor, _ b: NSColor) -> Double {
        func luminance(_ color: NSColor) -> Double {
            let c = color.usingColorSpace(.sRGB) ?? color
            func lin(_ v: CGFloat) -> Double {
                let d = Double(v)
                return d <= 0.03928 ? d / 12.92 : pow((d + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
        }
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private func color(_ theme: EditorTheme, _ token: ThemeColorToken) -> NSColor? {
        theme.hex(for: token).flatMap { ThemeColor.color(fromHex: $0) }
    }

    /// Themes that declare a fixed appearance and therefore must specify their
    /// own foreground colors rather than leaning on dynamic system colors.
    private var fixedThemes: [EditorTheme] {
        EditorTheme.builtInThemes.filter { $0.prefersDarkAppearance != nil }
    }

    func testFixedThemesSetCriticalForegroundTokens() {
        // These would otherwise fall back to dynamic `.labelColor` etc., which
        // resolve against the system appearance — illegible on a fixed canvas.
        let required: [ThemeColorToken] = [.background, .text, .heading]
        for theme in fixedThemes {
            for token in required {
                XCTAssertNotNil(
                    color(theme, token),
                    "\(theme.name) must set \(token.rawValue) explicitly"
                )
            }
        }
    }

    func testNoForegroundTokenIsIllegible() {
        // Catches the invisible/near-invisible bug class (an inverted or unset
        // token gives ~1:1). Body text and headings get a firmer floor than the
        // intentionally de-emphasized tokens (secondary text, comments) and the
        // canonical mid-contrast accents Solstice uses for links/syntax.
        let bodyFloor = 3.0, accentFloor = 2.5, mutedFloor = 1.9
        let floors: [ThemeColorToken: Double] = [
            .text: bodyFloor, .heading: bodyFloor,
            .link: accentFloor, .accent: accentFloor,
            .syntaxKeyword: accentFloor, .syntaxString: accentFloor,
            .syntaxNumber: accentFloor, .syntaxType: accentFloor, .syntaxAttribute: accentFloor,
            .secondaryText: mutedFloor, .syntaxComment: mutedFloor, .codeText: bodyFloor,
            .mathSource: mutedFloor,
        ]
        for theme in fixedThemes {
            guard let bg = color(theme, .background) else { continue }
            for (token, floor) in floors {
                guard let fg = color(theme, token) else { continue }
                let ratio = contrastRatio(fg, bg)
                XCTAssertGreaterThanOrEqual(
                    ratio,
                    floor,
                    "\(theme.name) \(token.rawValue) contrast \(String(format: "%.2f", ratio)):1 below \(floor):1"
                )
            }
        }
    }

    func testHighContrastThemesMeetAAA() {
        // Both the light and dark accessibility themes: body/headings at AAA
        // (7:1), color-coded syntax at AA normal (4.5:1).
        for theme in [EditorTheme.highContrast, EditorTheme.highContrastDark] {
            guard let bg = color(theme, .background) else { return XCTFail("no background for \(theme.name)") }
            for token in [ThemeColorToken.text, .heading] {
                XCTAssertGreaterThanOrEqual(
                    contrastRatio(color(theme, token)!, bg),
                    7.0,
                    "\(theme.name) \(token.rawValue) should reach AAA"
                )
            }
            for token in [ThemeColorToken.syntaxKeyword, .syntaxString, .syntaxNumber, .syntaxType, .syntaxAttribute] {
                XCTAssertGreaterThanOrEqual(
                    contrastRatio(color(theme, token)!, bg),
                    4.5,
                    "\(theme.name) \(token.rawValue) should reach AA"
                )
            }
        }
    }
}
