import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorThemeTests: XCTestCase {
    // MARK: Typography identity

    func testBuiltInThemesCarryDistinctTypographyNotOnlyColor() {
        XCTAssertEqual(EditorTheme.sepia.bodyFontName, "Iowan Old Style")
        XCTAssertEqual(EditorTheme.sepia.codeFontName, "Courier New")
        XCTAssertEqual(EditorTheme.daylight.codeFontName, "Menlo")
        XCTAssertEqual(EditorTheme.midnight.codeFontName, "Menlo")
        XCTAssertEqual(EditorTheme.solsticeLight.codeFontName, "Monaco")
        XCTAssertEqual(EditorTheme.solsticeDark.codeFontName, "Monaco")
        // Several themes carry distinct code faces, so the built-in set differs
        // in typography rather than only in color.
        let codeFonts = Set(EditorTheme.builtInThemes.compactMap { $0.codeFontName })
        XCTAssertGreaterThanOrEqual(codeFonts.count, 3, "themes should offer varied code typography")
    }

    // MARK: ThemeColor

    func testParsesSixDigitHex() throws {
        let color = try XCTUnwrap(ThemeColor.color(fromHex: "#268BD2")).usingColorSpace(.sRGB)!
        XCTAssertEqual(color.redComponent, 0x26 / 255.0, accuracy: 0.001)
        XCTAssertEqual(color.greenComponent, 0x8B / 255.0, accuracy: 0.001)
        XCTAssertEqual(color.blueComponent, 0xD2 / 255.0, accuracy: 0.001)
        XCTAssertEqual(color.alphaComponent, 1.0, accuracy: 0.001)
    }

    func testParsesShorthandAndAlphaAndNoHash() {
        XCTAssertNotNil(ThemeColor.color(fromHex: "#abc"))
        XCTAssertNotNil(ThemeColor.color(fromHex: "112233ff"))
        let semi = ThemeColor.color(fromHex: "#00000080")!.usingColorSpace(.sRGB)!
        XCTAssertEqual(semi.alphaComponent, 0x80 / 255.0, accuracy: 0.01)
    }

    func testRejectsMalformedHex() {
        XCTAssertNil(ThemeColor.color(fromHex: "#12"))
        XCTAssertNil(ThemeColor.color(fromHex: "#GGGGGG"))
        XCTAssertNil(ThemeColor.color(fromHex: "nope"))
    }

    func testHexRoundTrip() {
        let original = "#268BD2"
        let color = ThemeColor.color(fromHex: original)!
        XCTAssertEqual(ThemeColor.hex(from: color), original)
    }

    func testHexIncludesAlphaWhenTranslucent() {
        let color = ThemeColor.color(fromHex: "#11223380")!
        XCTAssertEqual(ThemeColor.hex(from: color), "#11223380")
    }

    // MARK: EditorTheme + palette

    func testSystemThemeFallsBackToSemanticColors() {
        let palette = ThemePalette(theme: .system)
        XCTAssertEqual(palette.color(.text), ThemeColorToken.text.semanticDefault)
        XCTAssertEqual(palette.color(.background), ThemeColorToken.background.semanticDefault)
    }

    func testCustomThemeResolvesSpecifiedToken() {
        let palette = ThemePalette(theme: .sepia)
        let bg = palette.color(.background).usingColorSpace(.sRGB)!
        XCTAssertEqual(ThemeColor.hex(from: bg), "#F4ECD8")
    }

    func testUnsetTokenFallsBackEvenInCustomTheme() {
        var theme = EditorTheme(name: "Partial", colors: [ThemeColorToken.text.rawValue: "#123456"])
        XCTAssertEqual(ThemePalette(theme: theme).color(.accent), ThemeColorToken.accent.semanticDefault)
        theme.setHex("#FF0000", for: .accent)
        XCTAssertEqual(ThemeColor.hex(from: ThemePalette(theme: theme).color(.accent)), "#FF0000")
    }

    func testSetHexNilRemovesOverride() {
        var theme = EditorTheme(name: "T", colors: [ThemeColorToken.text.rawValue: "#123456"])
        theme.setHex(nil, for: .text)
        XCTAssertNil(theme.hex(for: .text))
    }

    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(EditorTheme.solsticeDark)
        let decoded = try JSONDecoder().decode(EditorTheme.self, from: data)
        XCTAssertEqual(decoded, EditorTheme.solsticeDark)
    }

    func testHighlightTokenDefaultsToSystemYellow() {
        XCTAssertEqual(ThemePalette(theme: .system).color(.highlight), NSColor.systemYellow)
    }

    @MainActor
    func testInlineCodeIsMarkedForBadgeRendering() throws {
        // Inline code no longer sets a flat `.backgroundColor`; the text view
        // paints a rounded, theme-adaptive badge keyed on the
        // `.hiMarkdownInlineCode` marker (see drawInlineCodeBackgrounds).
        let renderer = MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, palette: ThemePalette(theme: .sepia))
        )
        let rendered = renderer.render("text `code` text", width: 600)
        let codeLocation = (rendered.string as NSString).range(of: "code").location
        XCTAssertEqual(rendered.attribute(.hiMarkdownInlineCode, at: codeLocation, effectiveRange: nil) as? Bool, true)
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: codeLocation, effectiveRange: nil) as? NSColor,
            ThemePalette(theme: .sepia).color(.codeText),
            "inline code should use the theme's code text color, not the global accent"
        )
        XCTAssertNil(
            rendered.attribute(.backgroundColor, at: codeLocation, effectiveRange: nil),
            "inline code should not set a flat background; the badge is drawn"
        )
    }

    @MainActor
    func testInlineCodeBadgeMarkerStaysOnRenderedContentOnly() throws {
        let renderer = MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, palette: ThemePalette(theme: .sepia))
        )
        let source = "Read `CONTRIBUTING.md` and ` docs/architecture.md ` first"
        let rendered = renderer.render(source, width: 600)
        let nsSource = source as NSString

        let firstContent = nsSource.range(of: "CONTRIBUTING.md")
        let firstOpeningTick = nsSource.range(of: "`")
        let firstClosingTick = NSRange(location: NSMaxRange(firstContent), length: 1)
        XCTAssertEqual(
            rendered.attribute(.hiMarkdownInlineCode, at: firstContent.location, effectiveRange: nil) as? Bool,
            true
        )
        XCTAssertNil(rendered.attribute(.hiMarkdownInlineCode, at: firstOpeningTick.location, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.hiMarkdownInlineCode, at: firstClosingTick.location, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.hiMarkdownInlineCode, at: NSMaxRange(firstClosingTick), effectiveRange: nil))

        let secondContent = nsSource.range(of: "docs/architecture.md")
        let normalizedPaddingBefore = NSRange(location: secondContent.location - 1, length: 1)
        let normalizedPaddingAfter = NSRange(location: NSMaxRange(secondContent), length: 1)
        XCTAssertEqual(
            rendered.attribute(.hiMarkdownInlineCode, at: secondContent.location, effectiveRange: nil) as? Bool,
            true
        )
        XCTAssertNil(rendered.attribute(
            .hiMarkdownInlineCode,
            at: normalizedPaddingBefore.location,
            effectiveRange: nil
        ))
        XCTAssertNil(rendered.attribute(
            .hiMarkdownInlineCode,
            at: normalizedPaddingAfter.location,
            effectiveRange: nil
        ))
    }

    func testInlineCodeBadgeLayoutUsesCompactCenteredChipMetrics() {
        let rect = NSRect(x: 12, y: 20, width: 80, height: 24)
        let badge = MarkdownInlineCodeBadgeLayout.badgeRect(
            for: rect,
            textContainerOrigin: NSPoint(x: 5, y: 7)
        )

        XCTAssertEqual(badge.minX, 16)
        XCTAssertEqual(badge.maxX, 98)
        XCTAssertEqual(badge.minY, 27)
        XCTAssertEqual(badge.maxY, 51)
    }

    func testInlineCodeBadgeHorizontalPaddingStaysTightNearAdjacentSpaces() {
        XCTAssertEqual(MarkdownInlineCodeBadgeLayout.horizontalPadding, 1)
    }

    func testInlineCodeBadgeTypographicRectUsesFontMetricsInsteadOfLineFragmentHeight() {
        let font = NSFont.monospacedSystemFont(ofSize: 17, weight: .regular)
        let glyphRect = NSRect(x: 40, y: 18, width: 160, height: 32)
        let baselineY: CGFloat = 46
        let badge = MarkdownInlineCodeBadgeLayout.badgeRect(
            forGlyphRect: glyphRect,
            baselineY: baselineY,
            font: font,
            textContainerOrigin: NSPoint(x: 12, y: 30)
        )

        XCTAssertEqual(badge.minX, 51)
        XCTAssertEqual(badge.maxX, 213)
        XCTAssertLessThan(
            badge.height,
            glyphRect.height,
            "inline-code badges should hug typographic bounds instead of inheriting a tall wrapped line fragment"
        )
        XCTAssertEqual(badge.midY, baselineY - (font.ascender + font.descender) / 2, accuracy: 1.5)
    }

    func testInlineCodeBadgeExtendsBeyondGlyphLineSoLineOnlyInvalidationIsInsufficient() {
        // A partial restyle invalidates only the edited glyph line, but the
        // pill is taller than the glyph run: it rises above the glyph top by the
        // font ascender plus vertical padding and drops below by the descender
        // plus padding. The renderer must therefore invalidate the badge's full
        // bounds, not just the line, or the pill repaints only as a sliver.
        let font = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        let glyphRect = NSRect(x: 40, y: 0, width: 50, height: font.ascender - font.descender)
        let baselineY = glyphRect.minY + font.ascender
        let badge = MarkdownInlineCodeBadgeLayout.badgeRect(
            forGlyphRect: glyphRect,
            baselineY: baselineY,
            font: font,
            textContainerOrigin: .zero
        )
        XCTAssertLessThan(badge.minY, glyphRect.minY, "badge top rises above the glyph rect")
        XCTAssertGreaterThan(badge.maxY, glyphRect.maxY, "badge bottom drops below the glyph rect")
    }

    func testWrappedInlineCodeBadgeRoundsEveryVisualFragment() {
        XCTAssertEqual(
            MarkdownInlineCodeBadgeLayout.cornerStyle(fragmentIndex: 0, fragmentCount: 1),
            MarkdownInlineCodeBadgeLayout.CornerStyle(roundsLeading: true, roundsTrailing: true)
        )
        XCTAssertEqual(
            MarkdownInlineCodeBadgeLayout.cornerStyle(fragmentIndex: 0, fragmentCount: 3),
            MarkdownInlineCodeBadgeLayout.CornerStyle(roundsLeading: true, roundsTrailing: true)
        )
        XCTAssertEqual(
            MarkdownInlineCodeBadgeLayout.cornerStyle(fragmentIndex: 1, fragmentCount: 3),
            MarkdownInlineCodeBadgeLayout.CornerStyle(roundsLeading: true, roundsTrailing: true)
        )
        XCTAssertEqual(
            MarkdownInlineCodeBadgeLayout.cornerStyle(fragmentIndex: 2, fragmentCount: 3),
            MarkdownInlineCodeBadgeLayout.CornerStyle(roundsLeading: true, roundsTrailing: true)
        )
    }

    func testSyntaxThemeUsesPaletteOverrideWhenSet() {
        var theme = EditorTheme(name: "T")
        theme.setHex("#FF00FF", for: .syntaxKeyword)
        let themed = SyntaxTheme(codeBlockTheme: .auto, palette: ThemePalette(theme: theme))
        XCTAssertEqual(ThemeColor.hex(from: themed.color(for: .keyword)), "#FF00FF")
    }

    func testSyntaxThemeFallsBackForUnsetTokens() {
        let theme = EditorTheme(name: "T") // sets no syntax tokens
        let themed = SyntaxTheme(codeBlockTheme: .light, palette: ThemePalette(theme: theme))
        let plain = SyntaxTheme(codeBlockTheme: .light)
        XCTAssertEqual(themed.color(for: .string), plain.color(for: .string))
        XCTAssertEqual(themed.color(for: .keyword), plain.color(for: .keyword))
    }

    func testDarkSyntaxAttributeUsesQuietBlueInsteadOfSystemPurple() {
        let color = SyntaxTheme(codeBlockTheme: .dark).color(for: .attribute)

        XCTAssertEqual(ThemeColor.hex(from: color.usingColorSpace(.sRGB)!), "#79C0FF")
        XCTAssertNotEqual(color, NSColor.systemPurple)
    }

    func testDarkSyntaxPaletteAvoidsSaturatedCandyColors() {
        let theme = SyntaxTheme(codeBlockTheme: .dark)
        let keyword = theme.color(for: .keyword).usingColorSpace(.sRGB)!
        let string = theme.color(for: .string).usingColorSpace(.sRGB)!
        let number = theme.color(for: .number).usingColorSpace(.sRGB)!

        XCTAssertEqual(ThemeColor.hex(from: keyword), "#F47067")
        XCTAssertEqual(ThemeColor.hex(from: string), "#8BCB88")
        XCTAssertEqual(ThemeColor.hex(from: number), "#D7BA7D")
        XCTAssertLessThan(
            keyword.blueComponent,
            0.55,
            "dark keywords should read as a calm red, not neon pink or purple"
        )
        XCTAssertLessThan(
            string.greenComponent,
            0.82,
            "dark strings should stay readable without glowing against the dark code panel"
        )
    }

    func testAutoSyntaxColorsResolveToLightAndDarkPalettes() throws {
        let color = SyntaxTheme(codeBlockTheme: .auto).color(for: .attribute)
        let light = try resolve(color, appearance: .aqua)
        let dark = try resolve(color, appearance: .darkAqua)

        XCTAssertEqual(ThemeColor.hex(from: light), "#693CAB")
        XCTAssertEqual(ThemeColor.hex(from: dark), "#79C0FF")
    }

    func testSyntaxKindTokenMapping() {
        XCTAssertEqual(ThemeColorToken.token(forSyntaxKind: .keyword), .syntaxKeyword)
        XCTAssertEqual(ThemeColorToken.token(forSyntaxKind: .comment), .syntaxComment)
        XCTAssertNil(ThemeColorToken.token(forSyntaxKind: .identifier))
        XCTAssertNil(ThemeColorToken.token(forSyntaxKind: .punctuation))
    }

    @MainActor
    func testThemedHeadingColorAppliesToRenderedHeading() throws {
        var theme = EditorTheme(name: "T")
        theme.setHex("#FF0000", for: .heading)
        let rendered = MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, palette: ThemePalette(theme: theme))
        ).render("# Heading\n\nbody", width: 600)
        // Location 0 is the concealed "#" markup (clear); the heading text
        // starts after "# ".
        let headingColor = try XCTUnwrap(rendered.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor)
        XCTAssertEqual(ThemeColor.hex(from: headingColor.usingColorSpace(.sRGB)!), "#FF0000")
    }

    func testHeadingDefaultsToTextColor() {
        XCTAssertEqual(ThemePalette(theme: .system).color(.heading), NSColor.labelColor)
    }

    func testExistingThemeSelectionsKeepTheirPersistedIDs() {
        let selections: [EditorTheme] = [
            .system, .sepia, .solsticeLight, .solsticeDark, .highContrast, .daylight,
            .midnight, .dusk, .typewriter, .highContrastDark, .glacier,
        ]
        for (offset, theme) in selections.enumerated() {
            let expected = String(format: "00000000-0000-0000-0000-%012X", offset + 1)
            XCTAssertEqual(theme.id.uuidString, expected, theme.name)
        }
    }

    func testBuiltInThemeIDsAreUnique() {
        let ids = EditorTheme.builtInThemes.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testDisplayNameLocalizesOnlyBuiltInThemes() {
        let localizedBuiltIn = EditorTheme.system.displayName { "localized:\($0)" }
        let customNamedLikeACommand = EditorTheme(name: "Bold").displayName { "localized:\($0)" }

        XCTAssertEqual(localizedBuiltIn, "localized:System")
        XCTAssertEqual(customNamedLikeACommand, "Bold")
    }

    private func resolve(_ color: NSColor, appearance name: NSAppearance.Name) throws -> NSColor {
        let appearance = try XCTUnwrap(NSAppearance(named: name))
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB)
        }
        return try XCTUnwrap(resolved)
    }
}
