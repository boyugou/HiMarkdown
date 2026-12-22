import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// End-to-end interactive editing through the real GUI code path: text is typed
/// with `NSTextView.insertText` (the exact method a keystroke triggers) into a
/// focused, windowed editor, then formatting is applied through the same
/// `@objc` menu actions the Format menu / toolbar invoke. This is the macOS
/// counterpart of the iOS `EditorFlowUITests` Bold-wraps-selection check — it
/// exercises typing -> EditorKit calculator -> applier -> source mutation
/// without relying on synthetic OS keystroke injection, which native text views
/// drop even when focused.
@MainActor
final class MarkdownInteractiveEditingFlowTests: XCTestCase {
    private func makeTypedEditor(_ typed: String) -> MarkdownTextViewContainer {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("")
        // The keyboard reaches the text view through insertText:replacementRange:;
        // calling it directly is the faithful "user types" path.
        container.textView.insertText(typed, replacementRange: NSRange(location: 0, length: 0))
        return container
    }

    private func select(_ substring: String, in container: MarkdownTextViewContainer) {
        let range = (container.textView.string as NSString).range(of: substring)
        XCTAssertNotEqual(range.location, NSNotFound, "fixture must contain \(substring)")
        container.textView.setSelectedRange(range)
    }

    func testTypingInsertsTheExactSourceBytes() {
        let container = makeTypedEditor("format this word")
        XCTAssertEqual(
            container.textView.string,
            "format this word",
            "typed characters land in the source verbatim"
        )
    }

    func testBoldWrapsTheSelectedWordWithStrongDelimiters() {
        let container = makeTypedEditor("format this word")
        select("word", in: container)

        container.applyStrongStyle()

        XCTAssertEqual(
            container.textView.string,
            "format this **word**",
            "Format > Bold wraps the selection in ** in the source"
        )
        // The post-edit selection hugs the wrapped word so a follow-up command
        // (or typing) replaces the content, not the delimiters.
        let selected = (container.textView.string as NSString).substring(with: container.textView.selectedRange())
        XCTAssertEqual(selected, "word", "the wrapped word stays selected, delimiters excluded")
    }

    func testItalicWrapsTheSelectedWordWithASingleAsterisk() {
        let container = makeTypedEditor("format this word")
        select("word", in: container)

        container.applyEmphasisStyle()

        XCTAssertEqual(
            container.textView.string,
            "format this *word*",
            "Format > Italic wraps the selection in * in the source"
        )
    }

    func testBoldTwiceRoundTripsBackToPlainText() {
        let container = makeTypedEditor("format this word")
        select("word", in: container)
        container.applyStrongStyle()
        XCTAssertEqual(container.textView.string, "format this **word**")

        // Re-select the now-wrapped inner word and toggle Bold off.
        select("word", in: container)
        container.applyStrongStyle()
        XCTAssertEqual(
            container.textView.string,
            "format this word",
            "applying Bold to an already-bold word removes the delimiters"
        )
    }

    func testBoldWithNoSelectionAppliesToTheTextTypedNext() {
        let container = makeTypedEditor("ab ")
        var text = "ab "
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
        container.textView.delegate = coordinator
        let end = (container.textView.string as NSString).length
        container.textView.setSelectedRange(NSRange(location: end, length: 0))

        container.applyStrongStyle()
        XCTAssertEqual(container.textView.string, "ab ", "Bold adds no markup until there is text to hold")

        container.textView.insertText("c", replacementRange: container.textView.selectedRange())
        XCTAssertEqual(container.textView.string, "ab **c**")
        XCTAssertEqual(
            container.textView.selectedRange(),
            NSRange(location: end + 3, length: 0),
            "the caret stays inside the bold text, ready for the next letter"
        )
    }

    func testRenderingAfterTheEditPreservesSourceFidelity() {
        let container = makeTypedEditor("format this word")
        select("word", in: container)
        container.applyStrongStyle()
        container.applyMarkdownRendering(preservingSelection: true)

        // The rendered attributed string carries attributes over the source; its
        // backing string must still equal the exact source bytes on disk.
        XCTAssertEqual(
            container.textView.textStorage?.string,
            "format this **word**",
            "rendering adds attributes only; the source bytes are unchanged"
        )
    }
}
