import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorBehaviorPreferenceToggleTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "EditorBehaviorPreferenceToggleTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testToggleSourceModeUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorBehaviorPreferenceToggle.toggle(.sourceCodeMode, in: defaults)

        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.sourceCodeModeKey), true)
    }

    func testToggleActiveLineHighlightUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorBehaviorPreferenceToggle.toggle(.activeLineHighlight, in: defaults)

        // Active-line highlight defaults to off, so the first toggle turns it on.
        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.activeLineHighlightKey), true)
    }

    func testToggleFocusModeFlipsExistingPreferenceValue() {
        defaults.set(true, forKey: EditorPreferences.focusModeKey)

        EditorBehaviorPreferenceToggle.toggle(.focusMode, in: defaults)

        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.focusModeKey), false)
    }

    func testToggleCodeBlockLineNumbersUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorBehaviorPreferenceToggle.toggle(.codeBlockLineNumbers, in: defaults)

        // Line numbers default on, so the first toggle turns them off.
        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.codeBlockLineNumbersKey), false)
    }

    func testToggleCodeBlockLineWrappingUsesDocumentedDefaultWhenNoPreferenceExists() {
        EditorBehaviorPreferenceToggle.toggle(.codeBlockLineWrapping, in: defaults)

        XCTAssertEqual(defaults.bool(forKey: EditorPreferences.codeBlockLineWrappingKey), false)
    }
}
