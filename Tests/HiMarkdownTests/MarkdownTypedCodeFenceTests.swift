import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTypedCodeFenceTests: XCTestCase {
    private func type(_ keys: String, in view: NSTextView) {
        for key in keys {
            if key == "\n" {
                view.insertNewline(nil)
            } else {
                view.insertText(String(key), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
    }

    func testTypingTheClosingFenceReusesTheHiddenDelimiterAndLeavesAVisibleCaret() {
        for fence in ["```", "~~~", "````"] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let view = container.textView
            container.updateText("")
            let code = fence + "swift\nlet n = 1\n"
            type(code, in: view)
            XCTAssertEqual(view.string, code + "\n" + fence)
            type(String(fence.dropLast()), in: view)
            XCTAssertEqual(view.string, code + fence.dropLast() + "\n" + fence)

            type(String(fence.suffix(1)), in: view)
            container.applyMarkdownRendering(preservingSelection: true)
            let closed = code + fence + "\n"
            XCTAssertEqual(view.string, closed)
            XCTAssertEqual(view.selectedRange(), NSRange(location: closed.utf16.count, length: 0))
            XCTAssertGreaterThan(view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height, 0)
            type("Next", in: view)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(view.string, closed + "Next")
            XCTAssertNil(view.textStorage?.attribute(.hiMarkdownCodeBlock, at: closed.utf16.count, effectiveRange: nil))
        }
    }

    func testClosingKeepsCRLFAndTheExistingCloserAndDoesNotTypeIntoTheNextBlock() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        let head = "  ~~~md\r\n  你好 👋🏽\r\n"
        let closing = "  ~~~~ \t"
        for suffix in ["# Next", "```\r\n另一个\r\n```", "\r\nAfter"] {
            let prefix = head + "  ~~"
            editor.container.updateText(prefix + "\r\n" + closing + "\r\n" + suffix)
            view.setSelectedRange(NSRange(location: prefix.utf16.count, length: 0))
            type("~Text", in: view)
            let rest = suffix.hasPrefix("\r\n") ? suffix : "\r\n" + suffix
            XCTAssertEqual(view.string, head + closing + "\r\nText" + rest)
        }
    }

    func testOnlyADelimiterThatClosesThisBlockOnItsLastLineFinishesTyping() {
        for (prefix, suffix) in [
            ("````\n``", "\n````"),
            ("~~~\n``", "\n~~~"),
            ("```\nprint ``", "\n```"),
            ("```\n    ``", "\n```"),
            ("```\n``", "x\n```"),
            ("```\n``", "\nbody\n```"),
            ("prefix\n``", "\n```")
        ] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let view = editor.container.textView
            editor.container.updateText(prefix + suffix)
            view.setSelectedRange(NSRange(location: prefix.utf16.count, length: 0))
            type("`", in: view)
            XCTAssertEqual(view.string, prefix + "`" + suffix)
        }
    }

    func testSourcePasteAndSelectionReplacementAreLiteral() {
        for operation in ["source", "paste", "replace"] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let view = editor.container.textView
            editor.container.sourceCodeMode = operation == "source"
            view.isPerformingPaste = operation == "paste"
            let selection = operation == "replace" ? "x" : ""
            editor.container.updateText("~~~\n~~" + selection + "\n~~~")
            view.setSelectedRange(NSRange(location: 6, length: selection.utf16.count))
            type("~", in: view)
            XCTAssertEqual(view.string, "~~~\n~~~\n~~~")
        }
    }

    func testTypingTheCloserIsOneReversibleEdit() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        let partial = "~~~\nbody\n~~\n~~~"
        editor.container.updateText(partial)
        let caret = NSRange(location: "~~~\nbody\n~~".utf16.count, length: 0)
        view.setSelectedRange(caret)
        let history = try XCTUnwrap(view.undoManager)
        type("~", in: view)
        XCTAssertEqual(view.string, "~~~\nbody\n~~~\n")
        history.undo()
        XCTAssertEqual(view.string, partial)
        history.redo()
        XCTAssertEqual(view.string, "~~~\nbody\n~~~\n")
        XCTAssertEqual(view.selectedRange(), NSRange(location: view.string.utf16.count, length: 0))
    }
}
