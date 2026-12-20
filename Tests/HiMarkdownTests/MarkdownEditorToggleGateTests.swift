import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The auto-pair and emoji-autocomplete preferences and their gating of the
/// paired-typing edit path.
@MainActor
final class MarkdownEditorToggleGateTests: XCTestCase {
    private let autoPairKey = EditorPreferences.autoPairDelimitersKey

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: autoPairKey)
        super.tearDown()
    }

    func testAutoPairAndEmojiDefaultOn() {
        let defaults = UserDefaults(suiteName: "editor-toggle-\(UUID().uuidString)")!
        XCTAssertTrue(EditorPreferences.autoPairDelimiters(in: defaults))
        XCTAssertTrue(EditorPreferences.emojiAutocomplete(in: defaults))
        defaults.set(false, forKey: EditorPreferences.autoPairDelimitersKey)
        defaults.set(false, forKey: EditorPreferences.emojiAutocompleteKey)
        XCTAssertFalse(EditorPreferences.autoPairDelimiters(in: defaults))
        XCTAssertFalse(EditorPreferences.emojiAutocomplete(in: defaults))
    }

    func testPairedTypingEditIsSkippedWhenAutoPairOff() {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("ab")
        editor.container.textView.setSelectedRange(NSRange(location: 1, length: 0))

        UserDefaults.standard.set(true, forKey: autoPairKey)
        XCTAssertTrue(
            editor.container.applyPairedDelimiterTypingEdit(
                delimiter: "(",
                replacementRange: NSRange(location: 1, length: 0)
            ),
            "with auto-pair on, typing a bracket performs the paired edit"
        )

        editor.container.updateText("ab")
        editor.container.textView.setSelectedRange(NSRange(location: 1, length: 0))
        UserDefaults.standard.set(false, forKey: autoPairKey)
        XCTAssertFalse(
            editor.container.applyPairedDelimiterTypingEdit(
                delimiter: "(",
                replacementRange: NSRange(location: 1, length: 0)
            ),
            "with auto-pair off, the paired edit is skipped so plain typing inserts the bare character"
        )
    }
}
