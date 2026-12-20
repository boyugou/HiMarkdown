import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownOrderedListTypingExperienceTests: XCTestCase {
    func testReturnContinuesAndExitsInFinalLayout() throws {
        for newline in ["\n", "\r\n"] {
            let text = "8. Previous" + newline + "9. First"
            let (editor, coordinator) = makeEditor(text)
            defer { withExtendedLifetime(coordinator) {} }
            let container = editor.container
            let view = container.textView
            container.preferredLineEnding = newline == "\n" ? .lf : .crlf

            view.insertNewline(nil)
            XCTAssertEqual(view.string, text + newline + "10. ")
            XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
            XCTAssertNotNil(container.sourceTextStorage.attribute(
                .hiMarkdownOrderedListDelimiter, at: view.selectedRange().location - 2, effectiveRange: nil
            ))
            let continuation = try caret(in: editor)
            container.applyMarkdownRendering(preservingSelection: true)
            assertSameCaret(continuation, try caret(in: editor))

            view.insertNewline(nil)
            XCTAssertEqual(view.string, text + newline + newline)
            XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
            let paragraph = try caret(in: editor)
            container.applyMarkdownRendering(preservingSelection: true)
            assertSameCaret(paragraph, try caret(in: editor))
        }
    }

    func testUncommittedNumberUsesTheSurroundingTextIndent() throws {
        for quote in ["", "> "] {
            for separator in [".", ")"] {
                let (editor, coordinator) = makeEditor(quote + "9")
                defer { withExtendedLifetime(coordinator) {} }
                let container = editor.container
                let view = container.textView
                let firstIndent = try paragraphStyle(in: view).headIndent
                view.insertText(separator, replacementRange: view.selectedRange())
                container.applyMarkdownRendering(preservingSelection: true)
                XCTAssertEqual(try paragraphStyle(in: view).headIndent, firstIndent, accuracy: 1)

                view.insertText(" ", replacementRange: view.selectedRange())
                XCTAssertGreaterThan(try paragraphStyle(in: view).headIndent, firstIndent + 10)
                XCTAssertEqual(view.string, quote + "9" + separator + " ")
            }
        }
    }

    func testReturnKeepsLongNumericPrefixAsProse() {
        let text = "1234567890. Reference"
        for quote in ["", "> "] {
            let (editor, coordinator) = makeEditor(quote + text)
            defer { withExtendedLifetime(coordinator) {} }
            let view = editor.container.textView
            view.insertNewline(nil)
            XCTAssertEqual(view.string, quote + text + (quote.isEmpty ? "\n\n" : "\n> "))
        }
    }

    func testOrderedListCommandKeepsLongReferenceNumber() {
        let text = "1234567890. Reference"
        let edit = MarkdownBlockEditor.orderedListEdit(text: text, selectedRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(edit?.replacementString, "1. " + text)
    }

    func testTabCommitsBareOrderedMarkerInAQuoteAndAfterAnItem() throws {
        for prefix in ["", "1. Previous\n", "> "] {
            let (editor, coordinator) = makeEditor(prefix + "2.")
            defer { withExtendedLifetime(coordinator) {} }
            let container = editor.container
            let view = container.textView
            view.insertTab(nil)
            XCTAssertEqual(view.string, prefix + "2.\t")
            let delimiter = view.selectedRange().location - 2
            XCTAssertNotNil(container.sourceTextStorage.attribute(
                .hiMarkdownOrderedListDelimiter, at: delimiter, effectiveRange: nil
            ))
        }
    }

    func testReturnAtNineDigitLimitRenumbersFollowingItemsInOneUndo() {
        let text = "999999999. First\n1. Second"
        let (editor, coordinator) = makeEditor(text)
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        view.setSelectedRange(NSRange(location: "999999999. First".utf16.count, length: 0))
        let before = view.selectedRange()
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "999999999. First\n1. \n2. Second")
        let after = view.selectedRange()
        view.undoManager?.undo()
        XCTAssertEqual(view.string, text)
        XCTAssertEqual(view.selectedRange(), before)
        view.undoManager?.redo()
        XCTAssertEqual(view.string, "999999999. First\n1. \n2. Second")
        XCTAssertEqual(view.selectedRange(), after)
    }

    func testReturnDoesNotRenumberAListAcrossAnEquation() {
        let text = "1. First\n2. Second\n\n$$\nx\n$$\n\n10. Separate"
        let (editor, coordinator) = makeEditor(text)
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        view.setSelectedRange(NSRange(location: "1. First".utf16.count, length: 0))
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "1. First\n2. \n3. Second\n\n$$\nx\n$$\n\n10. Separate")
    }

    func testReturnOutOfEmptyItemKeepsMixedLineEndingsSeparate() {
        let text = "1. First\r2. \n3. Third"
        let (editor, coordinator) = makeEditor(text)
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        view.setSelectedRange(NSRange(location: "1. First\r2. ".utf16.count, length: 0))
        view.insertNewline(nil)
        XCTAssertTrue(view.string.hasPrefix("1. First\r\r\n\n"))
        XCTAssertEqual(view.selectedRange().location, "1. First\r\r\n".utf16.count)
    }

    private func makeEditor(_ text: String) -> (MarkdownTextViewFocusedEditor, MarkdownEditorCoordinator) {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.window.layoutIfNeeded()
        let container = editor.container
        let coordinator = MarkdownEditorCoordinator(text: .constant(text))
        container.textView.delegate = coordinator
        container.updateText(text)
        container.textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        return (editor, coordinator)
    }

    private func paragraphStyle(in view: MarkdownTextView) throws -> NSParagraphStyle {
        let storage = try XCTUnwrap(view.textStorage)
        return try XCTUnwrap(storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
    }

    private func caret(in editor: MarkdownTextViewFocusedEditor) throws -> NSRect {
        let view = editor.container.textView
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        return view.convert(editor.window.convertFromScreen(rect), from: nil)
    }

    private func assertSameCaret(
        _ before: NSRect,
        _ after: NSRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThan(before.height, 10, file: file, line: line)
        XCTAssertEqual(before.minX, after.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(before.minY, after.minY, accuracy: 1, file: file, line: line)
        XCTAssertEqual(before.height, after.height, accuracy: 1, file: file, line: line)
    }
}
