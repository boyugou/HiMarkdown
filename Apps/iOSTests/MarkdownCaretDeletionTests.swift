import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Deletions as the keyboard asks for them: a character, a word or a line beside the caret, which
/// stands at `^`. The markup of deleted text goes with it, and no `**` loses its partner.
@MainActor
final class MarkdownCaretDeletionTests: XCTestCase {
    func testDeletionsFollowTheDisplayedText() {
        for (before, deleted, after) in [
            ("Some **bold^** word.", "bold", "Some ^ word."),
            ("Some **bold**^ word.", "bold**", "Some ^ word."),
            ("Some **b^** word.", "b", "Some ^ word."),
            ("Some **`x^`** word.", "x", "Some ^ word."),
            ("Some **two words**^ here.", "words**", "Some **two** ^ here."),
            ("Some **bo^ld** word.", "Some **bo", "^**ld** word."),
            ("Some ~~old~~^ x.", "~~", "Some ~~old^~~ x."),
            ("Some [l^](https://a.b) word.", nil, "Some [^](https://a.b) word."),
            ("Some plain^ word.", "plain", "Some ^ word.")
        ] as [(String, String?, String)] {
            let editor = editor(before)
            delete(deleted?.utf16.count ?? 1, in: editor)
            XCTAssertEqual(marking(editor), after, before)
        }
    }

    func testDeletingALineBreakJoinsTheDisplayedLines() {
        // The number of characters the keyboard asks for, behind the caret and in front of it.
        for (before, length, after) in [
            ("- a^\n- b", 1, "- a^b"), ("- a^\n- b", 3, "- a^b"), ("1. a^\n2. b\n3. c", 1, "1. a^b\n2. c"),
            ("> a^\n> b", 1, "> a^b"), ("a^\n\n# H", 1, "a^H"), ("a^\n\n1. b\n2. c", 1, "a^b\n\n1. c"),
            ("> [!NOTE]^\n> b", 1, "> [!NOTE]^\n> b"), ("a^\n\n> [!NOTE]\n> b", 4, "a^\n\n> [!NOTE]\n> b"),
            ("- a\n- ^b", -1, "- a\n\n^b"), ("- a\n- ^b", -4, "- a\n\n^b"), ("- a\n  - ^b", -2, "- a\n- ^b"),
            ("a\n\n# ^H", -2, "a\n\n^H"), ("- a\n\n^b", -1, "- a^b"), ("# H\n\n^b", -1, "# H^b")
        ] {
            let editor = editor(before)
            delete(abs(length), forward: length > 0, in: editor)
            XCTAssertEqual(marking(editor), after, "\(length) at \(before)")
        }
    }

    func testTypingAfterDeletingFormattedTextGoesOnInItsFormat() {
        let editor = editor("Some **bold^** word.")
        delete(4, in: editor)
        for key in ["n", "e", "w"] {
            editor.textView.insertText(key)
            editor.applyRendering(preservingSelection: true)
        }
        XCTAssertEqual(marking(editor), "Some **new^** word.")
    }

    private func editor(_ marked: String) -> MarkdownEditorController {
        let editor = MarkdownEditorController()
        editor.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        editor.replaceSource(marked.replacingOccurrences(of: "^", with: ""))
        editor.textViewDidBeginEditing(editor.textView)
        editor.textView.selectedRange = NSRange(location: (marked as NSString).range(of: "^").location, length: 0)
        editor.applyRendering(preservingSelection: true)
        return editor
    }

    /// The text view asks before it deletes, and deletes when the answer is yes.
    private func delete(_ length: Int, forward: Bool = false, in editor: MarkdownEditorController) {
        let view = editor.textView
        let caret = view.selectedRange.location
        let range = NSRange(location: forward ? caret : caret - length, length: length)
        if editor.textView(view, shouldChangeTextIn: range, replacementText: "") {
            view.textStorage.replaceCharacters(in: range, with: "")
            view.selectedRange = NSRange(location: range.location, length: 0)
            editor.textViewDidChange(view)
        }
        editor.applyRendering(preservingSelection: true)
    }

    private func marking(_ editor: MarkdownEditorController) -> String {
        (editor.textView.textStorage.string as NSString)
            .replacingCharacters(in: editor.textView.selectedRange, with: "^")
    }
}
