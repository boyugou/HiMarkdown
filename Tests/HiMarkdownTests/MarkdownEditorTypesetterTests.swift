import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// The system's typesetter keeps positions from the text it laid out last. Two open documents that
/// shared it could make the layout of one read past the end of its text.
@MainActor
final class MarkdownEditorTypesetterTests: XCTestCase {
    private func makeEditor() -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        return container
    }

    /// The smallest document and edits left of a random sequence that crashed. One of its letters,
    /// the Arabic beh, has two glyphs.
    func testEditingBesideAnotherDocumentKeepsLayoutInsideTheText() throws {
        let source = """
        >
        > ---|---
        > 1 ine
        > ```
        > code
        > ```

        [![badge](i.png)](https://x.example)

        A line with $x^2$ and ==marked== words. \u{20}
        After a hard break.

        [![badge](i.png)](https://x.example)

        [^1]: A note.

        $$
        \u{1F600} + 1
        $$

        [ref]: https://x.example

        12 + 34
        \u{645}\u{631}\u{62D}\u{628}\u{627} **\u{633}\u{644}\u{627}\u{645}*s
        [TOC]



        """
        let live = makeEditor()
        let other = makeEditor()
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        defer { withExtendedLifetime(coordinator) {} }
        live.textView.delegate = coordinator
        func type(_ text: String, replacing range: NSRange) {
            live.textView.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
            live.textView.insertText(text, replacementRange: range)
        }
        /// Shows the same text in the other editor, as when a second document is open.
        func render() {
            live.applyMarkdownRendering(preservingSelection: true)
            other.updateText(live.textView.string)
            other.textView.setSelectedRange(live.textView.selectedRange())
            other.clearLastRenderedParseState()
            other.applyMarkdownRendering(preservingSelection: true)
        }

        live.updateText(source)
        live.applyMarkdownRendering(preservingSelection: true)
        let typesetter = try XCTUnwrap(live.textView.layoutManager?.typesetter)
        XCTAssertFalse(typesetter === other.textView.layoutManager?.typesetter, "two editors share a typesetter")

        live.textView.setSelectedRange(NSRange(location: 202, length: 0))
        render()
        type(" ", replacing: NSRange(location: 0, length: 0))
        type("(", replacing: NSRange(location: 0, length: 0))
        type("", replacing: NSRange(location: 2, length: 1))
        render()
        type("\u{4F60}", replacing: NSRange(location: 85, length: 0))
        render()
        let length = live.textView.string.utf16.count
        type("", replacing: NSRange(location: 266, length: 1))
        XCTAssertEqual(live.textView.string.utf16.count, length - 1)
    }
}
