import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// Keys pressed in the code of a list item that starts with a fence. The caret stands at `^`.
@MainActor
final class MarkdownListItemCodeTypingTests: XCTestCase {
    private static let back = #selector(NSResponder.deleteBackward(_:))
    private static let forward = #selector(NSResponder.deleteForward(_:))
    private static let newLine = #selector(NSResponder.insertNewline(_:))

    func testAnItemOfCodeIsWrittenWithoutThinkingAboutItsIndentation() {
        let editor = editor("1. ^")
        type("```swift", in: editor)
        perform(Self.newLine, in: editor)
        type("if a {", in: editor)
        perform(Self.newLine, in: editor)
        type("  b", in: editor)
        perform(Self.newLine, in: editor)
        XCTAssertEqual(marking(editor), "1. ```swift\n   if a {\n     b\n     ^\n   ```")
        perform(Self.newLine, in: editor)
        type("Next", in: editor)
        XCTAssertEqual(marking(editor), "1. ```swift\n   if a {\n     b\n     \n   ```\n2. Next^")
        perform(Self.newLine, in: editor)
        perform(Self.newLine, in: editor)
        type("End", in: editor)
        XCTAssertEqual(marking(editor), "1. ```swift\n   if a {\n     b\n     \n   ```\n2. Next\n\nEnd^")
    }

    func testANewItemBehindCodeIsCounted() {
        let editor = editor("1. ```\n   a\n   ^\n   ```\n2. b\n3. c")
        perform(Self.newLine, in: editor)
        XCTAssertEqual(marking(editor), "1. ```\n   a\n   \n   ```\n2. ^\n3. b\n4. c")
        editor.container.textView.undoManager?.undo()
        XCTAssertEqual(editor.container.textView.string, "1. ```\n   a\n   \n   ```\n2. b\n3. c")
    }

    func testFinishingTheHiddenFenceContinuesAnOrderedList() {
        let editor = editor("10. ~~~\n    body\n    ~~^\n    ~~~\n11. next")
        type("~", in: editor)
        XCTAssertEqual(marking(editor), "10. ~~~\n    body\n    ~~~\n11. ^\n12. next")
        editor.container.textView.undoManager?.undo()
        XCTAssertEqual(marking(editor), "10. ~~~\n    body\n    ~~^\n    ~~~\n11. next")
    }

    func testArrowsAndLineStartKeepTheListIndentationOutOfTheCode() throws {
        let original = "1. ~~~\n   123\n   ~~~\n2. "
        let item = editor(original + "^")
        let view = item.container.textView
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        view.moveUp(nil)
        XCTAssertEqual(marking(item), "1. ~~~\n   ^123\n   ~~~\n2. ")
        type("9", in: item)
        XCTAssertEqual(marking(item), "1. ~~~\n   9^123\n   ~~~\n2. ")
        perform(Self.back, in: item)
        XCTAssertEqual(view.string, original)
        view.moveToBeginningOfLine(nil)
        type("8", in: item)
        XCTAssertEqual(marking(item), "1. ~~~\n   8^123\n   ~~~\n2. ")
    }

    func testOnlyTheListsOwnSpacesAreSkipped() {
        let item = editor("10. ~~~\n      ^x\n    ~~~")
        let view = item.container.textView
        view.moveLeft(nil)
        XCTAssertEqual(marking(item), "10. ~~~\n     ^ x\n    ~~~")
        view.moveLeft(nil)
        XCTAssertEqual(marking(item), "10. ~~~\n    ^  x\n    ~~~")
        view.moveLeft(nil)
        XCTAssertEqual(marking(item), "10. ~~~\n    ^  x\n    ~~~")
    }

    func testTypingOnALineWithoutIndentationStaysInTheCode() {
        for (before, text, after) in [
            ("- ```\n  a\n^\n  ```", "x", "- ```\n  a\n  x^\n  ```"),
            ("- ```\n  a\n^\n  ```", "(", "- ```\n  a\n  (^)\n  ```"),
            ("- ```\n^\n  ```", "\u{4F60}\u{597D}", "- ```\n  \u{4F60}\u{597D}^\n  ```")
        ] {
            let editor = editor(before)
            let source = editor.container.textView.string
            editor.container.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(marking(editor), after)
            editor.container.textView.undoManager?.undo()
            XCTAssertEqual(editor.container.textView.string, source)
        }
        let composing = editor("- ```\n^\n  ```")
        composing.container.textView.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        composing.container.textView.insertText("\u{4F60}", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(marking(composing), "- ```\n  \u{4F60}^\n  ```")
    }

    func testDeletingLeavesNoIndentationInTheMiddleOfALine() {
        for (before, command, after) in [
            ("- ```\n  a\n  ^b\n  ```", Self.back, "- ```\n  a^b\n  ```"),
            ("- ```\n  a^\n  b\n  ```", Self.forward, "- ```\n  a^b\n  ```"),
            ("- ```\n  a\n    ^b\n  ```", Self.back, "- ```\n  a\n   ^b\n  ```")
        ] {
            let editor = editor(before)
            let source = editor.container.textView.string
            perform(command, in: editor)
            XCTAssertEqual(marking(editor), after)
            editor.container.textView.undoManager?.undo()
            XCTAssertEqual(editor.container.textView.string, source)
        }
    }

    func testBackspaceAtTheStartOfTheCodeSelectsItLikeAnyOtherBlock() {
        let editor = editor("- ```\n  ^a\n  ```\n- b")
        perform(Self.back, in: editor)
        XCTAssertEqual(editor.container.textView.selectedRange(), NSRange(location: 2, length: 13))
        perform(Self.back, in: editor)
        XCTAssertEqual(marking(editor), "- ^\n- b")
        // The item with the code is not joined to the text above, which would show its fence.
        let above = self.editor("Text^\n\n- ```\n  a\n  ```")
        perform(Self.forward, in: above)
        XCTAssertEqual(marking(above), "Text^\n- ```\n  a\n  ```")
        perform(Self.forward, in: above)
        XCTAssertEqual(above.container.textView.selectedRange(), NSRange(location: 7, length: 13))
    }

    func testAClickBesideTheBulletGoesToTheCode() {
        let editor = editor("Text^\n\n- ```swift\n  let a = 1\n  ```")
        let view = editor.container.textView
        let code = (view.string as NSString).range(of: "let").location
        for location in [6, 8, 12, 16] {
            XCTAssertEqual(view.codeFenceContentRedirect(forCharacterIndex: location), code, "\(location)")
        }
        XCTAssertNil(view.codeFenceContentRedirect(forCharacterIndex: 2))
    }

    /// Whatever is typed, deleted or pasted between the fences, the code stays one block and the
    /// item below it stays an item.
    func testRandomEditingNeverBreaksTheCodeOutOfItsItem() {
        for seed in 0..<12 {
            var rng = SeededGenerator(state: 0xC0DE + UInt64(seed))
            let editor = editor("1. ```swift\n   let a = 1\n\n     let b = 2^\n   ```\n2. after")
            let view = editor.container.textView
            var log: [String] = []
            for _ in 0..<40 {
                let source = view.string as NSString
                let start = source.range(of: "\n").location + 1
                let end = source.range(of: "\n   ```\n").location
                guard end != NSNotFound, end >= start else { break }
                let from = Int.random(in: start...end, using: &rng)
                let length = Int.random(in: 0..<4, using: &rng) == 0 ? Int.random(in: 0...(end - from), using: &rng) : 0
                view.setSelectedRange(NSRange(location: from, length: length))
                log.append(source.replacingCharacters(in: NSRange(location: from, length: length), with: "^"))
                switch Int.random(in: 0..<8, using: &rng) {
                case 0, 1: log.append("back"); perform(Self.back, in: editor)
                case 2: log.append("forward"); perform(Self.forward, in: editor)
                case 3:
                    log.append("return")
                    // Return on an empty last line leaves the code, which is a test of its own.
                    let below = source.substring(from: from + length).drop { $0 == " " || $0 == "\n" }
                    if !below.hasPrefix("```") { perform(Self.newLine, in: editor) }
                case 4: log.append("paste"); paste("x\n  - y\n\nz", in: editor)
                case 5: log.append("space"); type(" ", in: editor)
                default: log.append("type"); type("w", in: editor)
                }
                let blocks = MarkdownParser().parse(view.string).blocks
                let code = blocks.filter { if case .fencedCodeBlock = $0.kind { true } else { false } }
                let isWhole = code.count == 1 && code[0].trailingMarkupRange != nil
                    && blocks.contains { $0.kind == .orderedListItem && $0.sourceRange.length == 8 }
                // A selection up to the opening fence is a block, and deleting it is not an edit of the code.
                guard isWhole else {
                    return XCTFail(
                        "seed \(seed):\n" + log.suffix(4).joined(separator: "\n--\n") + "\n--\n" + view
                            .string
                    )
                }
            }
        }
    }

    // MARK: - Helpers

    private typealias Editor = (
        container: MarkdownTextViewContainer, coordinator: MarkdownEditorCoordinator, window: NSWindow
    )

    private func editor(_ marked: String) -> Editor {
        let caret = (marked as NSString).range(of: "^").location
        let source = marked.replacingOccurrences(of: "^", with: "")
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        // Never on screen. The window gives the text view its undo manager.
        let window = NSWindow(contentRect: container.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = container
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        container.textView.delegate = coordinator
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        return (container, coordinator, window)
    }

    private func type(_ text: String, in editor: Editor) {
        for character in text {
            editor.container.textView.insertText(
                String(character), replacementRange: NSRange(location: NSNotFound, length: 0)
            )
        }
        editor.container.applyMarkdownRendering(preservingSelection: true)
    }

    private func paste(_ text: String, in editor: Editor) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        XCTAssertTrue(editor.container.pastePlainText(from: board))
        editor.container.applyMarkdownRendering(preservingSelection: true)
    }

    private func perform(_ command: Selector, in editor: Editor) {
        let textView = editor.container.textView
        if textView.delegate?.textView?(textView, doCommandBy: command) != true { textView.perform(command, with: nil) }
        editor.container.applyMarkdownRendering(preservingSelection: true)
    }

    private func marking(_ editor: Editor) -> String {
        let view = editor.container.textView
        return (view.string as NSString).replacingCharacters(in: view.selectedRange(), with: "^")
    }
}
