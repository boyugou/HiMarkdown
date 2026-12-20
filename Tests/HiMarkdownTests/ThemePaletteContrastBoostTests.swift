import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `contrastBoost` (fed from the system Increase Contrast setting) is a
/// post-process on `ThemePalette`, not a theme switch — it must raise the
/// muted/accent tokens' legibility on the CURRENTLY ACTIVE theme without
/// touching background/primary-text or unrelated tokens.
final class ThemePaletteContrastBoostTests: XCTestCase {
    /// WCAG relative-luminance contrast ratio between two opaque sRGB colors,
    /// matching `BuiltInThemeContrastTests`' helper.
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

    func testChangingContrastInvalidatesAnExistingRenderSettingsValue() {
        let plain = ThemePalette(theme: .sepia)
        let increased = ThemePalette(theme: .sepia, contrastBoost: true)
        XCTAssertNotEqual(plain, increased)
        XCTAssertEqual(increased, ThemePalette(theme: .sepia, contrastBoost: true))
    }

    func testBoostedSystemQuoteColorFollowsTheReadingAppearance() throws {
        let color = ThemePalette(theme: .system, contrastBoost: true).color(.secondaryText)
        func red(in name: NSAppearance.Name) throws -> CGFloat {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            var component: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                component = color.usingColorSpace(.sRGB)?.redComponent ?? 0
            }
            return component
        }
        XCTAssertGreaterThan(try red(in: .darkAqua), try red(in: .aqua) + 0.4)
    }

    func testBoostRaisesMutedTokenContrastAgainstBackground() {
        let plain = ThemePalette(theme: .sepia)
        let boosted = ThemePalette(theme: .sepia, contrastBoost: true)
        let background = plain.color(.background)

        for token: ThemeColorToken in [.secondaryText, .syntaxComment] {
            let before = contrastRatio(plain.color(token), background)
            let after = contrastRatio(boosted.color(token), background)
            XCTAssertGreaterThan(after, before, "\(token.rawValue) contrast should increase under contrastBoost")
        }
    }

    func testBoostChangesAccentAndLinkColors() {
        let plain = ThemePalette(theme: .sepia)
        let boosted = ThemePalette(theme: .sepia, contrastBoost: true)

        for token: ThemeColorToken in [.accent, .link] {
            XCTAssertNotEqual(plain.color(token), boosted.color(token), "\(token.rawValue) should be saturated")
        }
    }

    func testBoostLeavesBackgroundAndPrimaryTextUnchanged() {
        let plain = ThemePalette(theme: .sepia)
        let boosted = ThemePalette(theme: .sepia, contrastBoost: true)

        for token: ThemeColorToken in [.background, .text, .heading, .codeBackground, .highlight] {
            XCTAssertEqual(
                plain.color(token),
                boosted.color(token),
                "\(token.rawValue) should be untouched by contrastBoost"
            )
        }
    }

    func testDefaultInitializerMatchesExplicitFalse() {
        let implicit = ThemePalette(theme: .sepia)
        let explicit = ThemePalette(theme: .sepia, contrastBoost: false)

        for token in ThemeColorToken.allCases {
            XCTAssertEqual(implicit.color(token), explicit.color(token), "\(token.rawValue) mismatch")
        }
    }

    func testHighContrastThemeStillReachesAAAWhenBoosted() {
        // Boosting an already-maximal-contrast theme must not push a color
        // out of its valid range or otherwise regress it below AAA.
        let boosted = ThemePalette(theme: .highContrast, contrastBoost: true)
        let background = boosted.color(.background)
        for token: ThemeColorToken in [.text, .heading] {
            XCTAssertGreaterThanOrEqual(contrastRatio(boosted.color(token), background), 7.0)
        }
    }
}
