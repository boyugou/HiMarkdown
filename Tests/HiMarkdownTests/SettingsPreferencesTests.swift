import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SettingsPreferencesTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "SettingsPreferencesTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Defaults

    func testLoadingDefaultsWhenNoValueSet() {
        XCTAssertNil(defaults.object(forKey: EditorPreferences.editorWidthKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.centerEditorKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.fullWidthEditorKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.outlineVisibleKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.activeLineHighlightKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.markdownSubscriptKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.codeBlockThemeKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.codeBlockLineNumbersKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.codeBlockLineWrappingKey))
        XCTAssertNil(defaults.object(forKey: EditorPreferences.defaultCodeBlockLanguageKey))

        XCTAssertEqual(EditorPreferences.defaultEditorWidth, 680)
        XCTAssertTrue(EditorPreferences.defaultCenterEditor)
        XCTAssertFalse(EditorPreferences.defaultFullWidthEditor)
        XCTAssertFalse(EditorPreferences.defaultOutlineVisible)
        XCTAssertFalse(EditorPreferences.defaultActiveLineHighlight)
        XCTAssertFalse(EditorPreferences.defaultTypewriterMode)
        XCTAssertFalse(EditorPreferences.defaultFocusMode)
        XCTAssertFalse(EditorPreferences.defaultSourceCodeMode)
        XCTAssertFalse(EditorPreferences.defaultSaveUntitledByDefault)
        XCTAssertTrue(EditorPreferences.defaultRestoreLastDocument)
        XCTAssertTrue(EditorPreferences.defaultMarkdownSubscript)
        XCTAssertTrue(EditorPreferences.defaultMarkdownSuperscript)
        XCTAssertTrue(EditorPreferences.defaultMarkdownHighlight)
        XCTAssertTrue(EditorPreferences.defaultMarkdownInlineMath)
        XCTAssertTrue(EditorPreferences.defaultMarkdownFootnotes)
        XCTAssertEqual(EditorPreferences.defaultCodeBlockTheme, CodeBlockTheme.auto.rawValue)
        XCTAssertTrue(EditorPreferences.defaultCodeBlockLineNumbers)
        XCTAssertTrue(EditorPreferences.defaultCodeBlockLineWrapping)
        XCTAssertEqual(EditorPreferences.defaultCodeBlockLanguage, "")
    }

    // MARK: - Round-trip persistence

    func testWritingThenReadingThroughFreshSuiteReturnsValue() {
        defaults.set(640.0, forKey: EditorPreferences.editorWidthKey)
        defaults.set(false, forKey: EditorPreferences.centerEditorKey)
        defaults.set(true, forKey: EditorPreferences.fullWidthEditorKey)
        defaults.set(false, forKey: EditorPreferences.outlineVisibleKey)
        defaults.set(true, forKey: EditorPreferences.typewriterModeKey)
        defaults.set(CodeBlockTheme.dark.rawValue, forKey: EditorPreferences.codeBlockThemeKey)
        defaults.set(true, forKey: EditorPreferences.codeBlockLineNumbersKey)
        defaults.set(false, forKey: EditorPreferences.codeBlockLineWrappingKey)
        defaults.set("swift", forKey: EditorPreferences.defaultCodeBlockLanguageKey)

        let reopened = UserDefaults(suiteName: suiteName)!
        XCTAssertEqual(reopened.double(forKey: EditorPreferences.editorWidthKey), 640.0)
        XCTAssertEqual(reopened.bool(forKey: EditorPreferences.centerEditorKey), false)
        XCTAssertEqual(reopened.bool(forKey: EditorPreferences.fullWidthEditorKey), true)
        XCTAssertEqual(reopened.bool(forKey: EditorPreferences.outlineVisibleKey), false)
        XCTAssertEqual(reopened.bool(forKey: EditorPreferences.typewriterModeKey), true)
        XCTAssertEqual(
            reopened.string(forKey: EditorPreferences.codeBlockThemeKey),
            CodeBlockTheme.dark.rawValue
        )
        XCTAssertTrue(reopened.bool(forKey: EditorPreferences.codeBlockLineNumbersKey))
        XCTAssertFalse(reopened.bool(forKey: EditorPreferences.codeBlockLineWrappingKey))
        XCTAssertEqual(reopened.string(forKey: EditorPreferences.defaultCodeBlockLanguageKey), "swift")
    }

    // MARK: - Reset scoping

    func testResetWipesOnlyTargetedKeys() {
        // Write a value in every group.
        defaults.set(900.0, forKey: EditorPreferences.editorWidthKey)            // general
        defaults.set(false, forKey: EditorPreferences.outlineVisibleKey)         // general
        defaults.set(22.0, forKey: EditorPreferences.fontSizeKey)                // editor
        defaults.set(false, forKey: EditorPreferences.markdownSubscriptKey)      // markdown
        defaults.set("swift", forKey: EditorPreferences.defaultCodeBlockLanguageKey) // appearance
        defaults.set(CodeBlockTheme.light.rawValue, forKey: EditorPreferences.codeBlockThemeKey) // appearance
        defaults.set(true, forKey: EditorPreferences.codeBlockLineNumbersKey) // appearance
        defaults.set(false, forKey: EditorPreferences.codeBlockLineWrappingKey) // appearance

        EditorPreferences.resetKeys(EditorPreferences.editorResetKeys, in: defaults)

        // Editor group cleared.
        XCTAssertNil(defaults.object(forKey: EditorPreferences.fontSizeKey))
        // Other groups untouched.
        XCTAssertEqual(defaults.double(forKey: EditorPreferences.editorWidthKey), 900.0)
        XCTAssertFalse(defaults.bool(forKey: EditorPreferences.outlineVisibleKey))
        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.markdownSubscriptKey), false)
        XCTAssertEqual(
            defaults.string(forKey: EditorPreferences.codeBlockThemeKey),
            CodeBlockTheme.light.rawValue
        )
        XCTAssertTrue(defaults.bool(forKey: EditorPreferences.codeBlockLineNumbersKey))
        XCTAssertFalse(defaults.bool(forKey: EditorPreferences.codeBlockLineWrappingKey))

        EditorPreferences.resetKeys(EditorPreferences.appearanceResetKeys, in: defaults)
        XCTAssertNil(defaults.object(forKey: EditorPreferences.defaultCodeBlockLanguageKey))
    }

    func testResetGroupsAreDisjoint() {
        let groups: [[String]] = [
            EditorPreferences.generalResetKeys,
            EditorPreferences.editorResetKeys,
            EditorPreferences.markdownResetKeys,
            EditorPreferences.appearanceResetKeys,
        ]
        var seen = Set<String>()
        for group in groups {
            for key in group {
                XCTAssertFalse(seen.contains(key), "Key \(key) appears in multiple reset groups")
                seen.insert(key)
            }
        }
    }

    func testCodeBlockThemeRoundTripsViaRawValue() {
        for theme in CodeBlockTheme.allCases {
            XCTAssertEqual(CodeBlockTheme(rawValue: theme.rawValue), theme)
        }
    }
}
