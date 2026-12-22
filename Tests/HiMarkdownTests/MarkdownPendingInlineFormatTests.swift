import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownPendingInlineFormatTests: XCTestCase {
    func testTypedTextIsEnclosedWithSpacesOutside() throws {
        let start = NSRange(location: 3, length: 0)
        let bold = try XCTUnwrap(MarkdownPendingInlineFormat(style: .strong, text: "ab ", selection: start))
        func result(_ typed: String, _ format: MarkdownPendingInlineFormat) -> String? {
            guard case .enclose(let edit) = format.resolve(typed: typed) else { return nil }
            return ("ab " + typed as NSString).replacingCharacters(
                in: edit.replacementRange,
                with: edit.replacementString
            )
        }
        XCTAssertEqual(result("x", bold), "ab **x**")
        XCTAssertEqual(result(" word ", bold), "ab  **word** ")
        XCTAssertEqual(result("你好", bold), "ab **你好**")
        XCTAssertEqual(result("👩‍👩‍👧", bold), "ab **👩‍👩‍👧**")
        let code = try XCTUnwrap(MarkdownPendingInlineFormat(style: .code, text: "ab ", selection: start))
        XCTAssertEqual(result("x", try XCTUnwrap(code.toggling(.strong))), "ab **`x`**", "Code stays innermost")
        XCTAssertNil(bold.toggling(.strong))
        XCTAssertEqual(bold.resolve(typed: "one\ntwo"), .discard)
        XCTAssertEqual(bold.resolve(typed: "**"), .discard, "Typed delimiters are formatting by hand")
        guard case .wait(let moved) = bold.resolve(typed: "  ") else { return XCTFail("Spaces wait for a word") }
        XCTAssertEqual(moved.caret, 5)
    }

    func testAFormatIsNotHeldWhereTheCommandRemovesOne() {
        XCTAssertNil(MarkdownPendingInlineFormat(
            style: .strong, text: "**word**", selection: NSRange(location: 4, length: 0)
        ))
        XCTAssertNil(MarkdownPendingInlineFormat(
            style: .strong, text: "word", selection: NSRange(location: 0, length: 4)
        ))
    }

    private final class Host {
        var text: String
        let container: MarkdownTextViewContainer
        let window: NSWindow
        private var coordinator: MarkdownEditorCoordinator?

        @MainActor
        init(_ source: String) {
            text = source
            let editor = makeMarkdownTextViewFocusedEditor()
            container = editor.container
            window = editor.window
            let coordinator = MarkdownEditorCoordinator(text: Binding(
                get: { [unowned self] in text }, set: { [unowned self] in text = $0 }
            ))
            self.coordinator = coordinator
            container.textView.delegate = coordinator
            container.updateText(source)
            container.textView.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        }

        @MainActor
        func type(_ string: String) {
            container.textView.insertText(string, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func testMacBoldOnAnEmptyLineWaitsForText() {
        let source = "Intro\n\n"
        let host = Host(source)
        host.container.applyStrongStyle()
        XCTAssertEqual(host.container.textView.string, source, "Four asterisks would draw a divider")
        host.type("a")
        host.type("b")
        XCTAssertEqual(host.container.textView.string, "Intro\n\n**ab**")
        XCTAssertEqual(host.text, "Intro\n\n**ab**")
        for _ in 0..<6 where host.container.textView.undoManager?.canUndo == true {
            host.container.textView.undoManager?.undo()
        }
        XCTAssertEqual(host.text, source)
    }

    func testMacFormatIsGivenUpWhenTheCaretMoves() {
        let host = Host("Intro\n\n")
        host.container.applyEmphasisStyle()
        host.container.textView.setSelectedRange(NSRange(location: 2, length: 0))
        host.type("x")
        XCTAssertEqual(host.text, "Inxtro\n\n")

        let toggled = Host("Intro\n\n")
        toggled.container.applyEmphasisStyle()
        toggled.container.applyEmphasisStyle()
        toggled.type("x")
        XCTAssertEqual(toggled.text, "Intro\n\nx")
    }

    func testABlockCommandGivesTheHeldFormatUp() {
        let heading = Host("")
        heading.container.applyStrongStyle()
        heading.container.applyHeadingLevel(1)
        heading.type("x")
        XCTAssertEqual(heading.text, "# x")

        let list = Host("hello ")
        list.container.applyStrongStyle()
        list.container.applyUnorderedListStyle()
        list.type("x")
        XCTAssertEqual(list.text, "- hello x")
    }

    func testUndoNeverEnclosesTheTextItBringsBack() {
        let host = Host("keep ")
        host.type("word")
        let view = host.container.textView
        view.breakUndoCoalescing()
        for _ in 0..<4 { view.deleteBackward(nil) }
        XCTAssertEqual(host.text, "keep ")
        host.container.applyStrongStyle()
        view.undoManager?.undo()
        XCTAssertFalse(host.text.contains("*"), host.text)
    }

    func testMacInputMethodCommitsBeforeTheFormatIsApplied() {
        let host = Host("")
        let view = host.container.textView
        host.container.applyStrongStyle()
        let anywhere = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: anywhere)
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(view.string, "ni")
        host.type("你")
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.string, "**你**")
        XCTAssertEqual(host.text, "**你**")
    }

    func testSourceModeShowsThePairDirectly() {
        let host = Host("Word ")
        host.container.sourceCodeMode = true
        host.container.textView.setSelectedRange(NSRange(location: 5, length: 0))
        host.container.applyStrongStyle()
        XCTAssertEqual(host.container.textView.string, "Word ****")
    }
}
