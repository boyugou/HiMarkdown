import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Covers the iOS reader theme store: persistence, the render settings it
/// produces, and the chrome appearance it maps each built-in theme onto. The
/// settings sheet itself is verified visually; this guards the value logic the
/// sheet drives.
final class EditorPreferenceStoreThemeTests: XCTestCase {
    private let themeKey = "himarkdown.selectedThemeID"
    private var savedThemeRaw: Any?

    override func setUp() {
        super.setUp()
        savedThemeRaw = UserDefaults.standard.object(forKey: themeKey)
    }

    override func tearDown() {
        if let savedThemeRaw {
            UserDefaults.standard.set(savedThemeRaw, forKey: themeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: themeKey)
        }
        super.tearDown()
    }

    func testAccentPresetsResolveSavedIDsAndFallBackToTeal() {
        XCTAssertEqual(MarkdownAccent.preset(forID: "missing").id, "teal")
        for accent in MarkdownAccent.all {
            XCTAssertEqual(MarkdownAccent.preset(forID: accent.id), accent)
        }
        for (style, rgb) in [(UIUserInterfaceStyle.light, 0x1F6F78), (.dark, 0x4CBBC8)] {
            let color = MarkdownAccent.default.color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            let expected = UIColor(
                red: CGFloat(rgb >> 16) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255,
                alpha: 1
            )
            XCTAssertEqual(color, expected)
        }
    }

    func testDefaultsToSystemThemeWhenNothingStored() {
        UserDefaults.standard.removeObject(forKey: themeKey)
        XCTAssertEqual(EditorPreferenceStore.selectedTheme.id, EditorTheme.system.id)
    }

    func testDefaultsToSystemWhenStoredIdIsUnknown() {
        UserDefaults.standard.set(UUID().uuidString, forKey: themeKey)
        XCTAssertEqual(EditorPreferenceStore.selectedTheme.id, EditorTheme.system.id)
    }

    func testSelectedThemeRoundTrips() {
        for theme in EditorTheme.builtInThemes {
            EditorPreferenceStore.selectedTheme = theme
            XCTAssertEqual(
                EditorPreferenceStore.selectedTheme.id,
                theme.id,
                "\(theme.name) should persist and read back"
            )
        }
    }

    func testThemedRenderSettingsCarryTheSelectedPalette() {
        EditorPreferenceStore.selectedTheme = EditorTheme.midnight
        let midnight = EditorPreferenceStore.themedRenderSettings()
        EditorPreferenceStore.selectedTheme = EditorTheme.daylight
        let daylight = EditorPreferenceStore.themedRenderSettings()

        // A dark and a light theme must resolve different backgrounds, proving
        // the palette (not just the font size) flows into the render settings.
        let darkBG = midnight.palette.color(.background)
        let lightBG = daylight.palette.color(.background)
        XCTAssertNotEqual(darkBG, lightBG)
    }

    @MainActor
    func testLiveContrastTraitRestylesLinksWithoutReplacingTheDocument() throws {
        EditorPreferenceStore.selectedTheme = .sepia
        let host = EditorViewController(document: MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/unused.md")))
        host.loadViewIfNeeded()
        host.traitOverrides.accessibilityContrast = .normal
        host.updateTraitsIfNeeded()
        let controller = host.controller
        let source = "> A quote with [a link](https://example.com)."
        controller.source = source
        let storage = controller.textView.textStorage
        let quote = (source as NSString).range(of: "quote").location
        let link = (source as NSString).range(of: "a link").location
        let selection = NSRange(location: quote, length: 0)
        controller.textView.selectedRange = selection
        let revision = controller.parseCache.characterRevision
        let paper = ThemePalette(theme: .sepia).color(.background)
        XCTAssertEqual(controller.textView.backgroundColor, paper)
        XCTAssertEqual(host.view.backgroundColor, paper)
        func color() throws -> UIColor {
            try XCTUnwrap(storage.attribute(.foregroundColor, at: link, effectiveRange: nil) as? UIColor)
        }
        let original = try color()
        host.traitOverrides.accessibilityContrast = .high
        host.updateTraitsIfNeeded()
        XCTAssertNotEqual(try color(), original)
        host.traitOverrides.accessibilityContrast = .normal
        host.updateTraitsIfNeeded()
        XCTAssertEqual(try color(), original)
        XCTAssertEqual(controller.textView.selectedRange, selection)
        XCTAssertEqual(controller.parseCache.characterRevision, revision)
        XCTAssertEqual(controller.source, source)
    }

    func testThemedRenderSettingsTrackBodyFontSize() {
        EditorPreferenceStore.selectedTheme = EditorTheme.system
        let original = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = original }
        EditorPreferenceStore.bodyFontSize = 22
        XCTAssertEqual(EditorPreferenceStore.themedRenderSettings().bodyFontSize, 22)
    }

    func testOlderMinimumSizeReadsAtTheFirstRenderableStep() {
        let defaults = UserDefaults.standard
        let key = "himarkdown.bodyFontSize"
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }
        defaults.set(12, forKey: key)
        XCTAssertEqual(EditorPreferenceStore.bodyFontSize, EditorRenderSettings.fontSizeRange.lowerBound)
        XCTAssertEqual(EditorPreferenceStore.themedRenderSettings().bodyFontSize, EditorPreferenceStore.bodyFontSize)
    }

    func testThemedRenderSettingsWithNoTraitCollectionUsesTheRawStoredSize() {
        EditorPreferenceStore.selectedTheme = EditorTheme.system
        let original = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = original }
        EditorPreferenceStore.bodyFontSize = 17
        XCTAssertEqual(EditorPreferenceStore.themedRenderSettings(scaledFor: nil).bodyFontSize, 17)
    }

    func testThemedRenderSettingsScalesUpForALargerAccessibilityTextSize() {
        EditorPreferenceStore.selectedTheme = EditorTheme.system
        let original = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = original }
        EditorPreferenceStore.bodyFontSize = 17

        let unscaledTrait = UITraitCollection(preferredContentSizeCategory: .large)
        let unscaled = EditorPreferenceStore.themedRenderSettings(scaledFor: unscaledTrait)

        let accessibilityTrait = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let scaled = EditorPreferenceStore.themedRenderSettings(scaledFor: accessibilityTrait)

        XCTAssertGreaterThan(
            scaled.bodyFontSize,
            unscaled.bodyFontSize,
            "a larger accessibility text-size category should raise the effective body size"
        )
    }

    func testThemedRenderSettingsScaledSizeCanExceedTheSliderCeiling() {
        // `fontSizeRange` (the slider/zoom UI's own range) tops out at 28; the
        // Dynamic-Type-scaled effective size must not be silently clamped back
        // down to it.
        EditorPreferenceStore.selectedTheme = EditorTheme.system
        let original = EditorPreferenceStore.bodyFontSize
        defer { EditorPreferenceStore.bodyFontSize = original }
        EditorPreferenceStore.bodyFontSize = EditorRenderSettings.fontSizeRange.upperBound

        let accessibilityTrait = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let scaled = EditorPreferenceStore.themedRenderSettings(scaledFor: accessibilityTrait)

        XCTAssertGreaterThan(scaled.bodyFontSize, EditorRenderSettings.fontSizeRange.upperBound)
    }

    func testInterfaceStyleMapsEachBuiltInTheme() {
        let expected: [String: UIUserInterfaceStyle] = [
            "System": .unspecified,
            "Daylight": .light,
            "Sepia": .light,
            "Solstice Light": .light,
            "High Contrast": .light,
            "Typewriter": .light,
            "Midnight": .dark,
            "Solstice Dark": .dark,
            "Dusk": .dark,
            "Glacier": .dark,
            "High Contrast Dark": .dark
        ]
        for theme in EditorTheme.builtInThemes {
            EditorPreferenceStore.selectedTheme = theme
            guard let want = expected[theme.name] else {
                XCTFail("unmapped built-in theme \(theme.name)")
                continue
            }
            XCTAssertEqual(
                EditorPreferenceStore.selectedThemeInterfaceStyle,
                want,
                "\(theme.name) should pin chrome to \(want.rawValue)"
            )
        }
    }
}
