import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownSourceTypingExperienceTests: XCTestCase {
    func testFirstCharacterKeepsTheEmptySourceInsertionColumn() throws {
        for prefix in ["", "one\n", "one\n\n", "one\r\n"] {
            let (editor, coordinator) = makeSourceEditor(prefix)
            defer { withExtendedLifetime(coordinator) {} }
            let container = editor.container
            let view = container.textView
            let offset = view.selectedRange().location
            let blank = try caret(in: editor)
            XCTAssertGreaterThan(blank.height, 10, "source \(prefix.debugDescription)")

            view.insertText("x", replacementRange: view.selectedRange())
            let typed = try glyphRect(at: offset, in: view)
            container.applyMarkdownRendering(preservingSelection: true)
            let highlighted = try glyphRect(at: offset, in: view)
            for rect in [typed, highlighted] {
                XCTAssertEqual(blank.minX, rect.minX, accuracy: 1, "source \(prefix.debugDescription)")
                XCTAssertEqual(blank.midY, rect.midY, accuracy: 2, "source \(prefix.debugDescription)")
            }
        }
    }

    func testReturnKeepsSourceColumnStableWhenLineNumbersGainADigit() throws {
        let (editor, coordinator) = makeSourceEditor(Array(repeating: "line", count: 98).joined(separator: "\n"))
        defer { withExtendedLifetime(coordinator) {} }
        let container = editor.container
        let view = container.textView
        let column = try glyphRect(at: 0, in: view).minX
        view.insertNewline(nil)
        XCTAssertEqual(view.string.components(separatedBy: "\n").count, 99)

        view.insertNewline(nil)
        XCTAssertEqual(view.string.components(separatedBy: "\n").count, 100)
        let nextLine = try caret(in: editor)
        var lastNumber: Int?
        view.enumerateSourceLineNumbers(in: view.visibleRect) { number, _, _ in lastNumber = number }
        XCTAssertEqual(lastNumber, 100)
        XCTAssertEqual(nextLine.minX, column, accuracy: 1, "immediately after Return")
        let offset = view.selectedRange().location
        view.insertText("x", replacementRange: view.selectedRange())
        XCTAssertEqual(try glyphRect(at: offset, in: view).minX, column, accuracy: 1, "immediately after typing")
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(try glyphRect(at: 0, in: view).minX, column, accuracy: 1, "after highlighting")
        XCTAssertEqual(try glyphRect(at: offset, in: view).minX, column, accuracy: 1, "after highlighting")

        view.deleteBackward(nil)
        view.deleteBackward(nil)
        XCTAssertEqual(view.string.components(separatedBy: "\n").count, 99)
        XCTAssertEqual(try caret(in: editor).minX, column, accuracy: 1, "after deleting the new line")
        view.enumerateSourceLineNumbers(in: view.visibleRect) { number, _, _ in lastNumber = number }
        XCTAssertEqual(lastNumber, 99)
    }

    func testEmptySourceRowsKeepTheirBaselineThroughReturnAndTyping() throws {
        for newline in ["\n", "\r\n"] {
            let text = "one" + newline
            let (editor, coordinator) = makeSourceEditor(text)
            defer { withExtendedLifetime(coordinator) {} }
            let view = editor.container.textView
            func baselines() throws -> [CGFloat] {
                let manager = try XCTUnwrap(view.layoutManager)
                manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
                var result: [CGFloat] = []
                view.enumerateSourceLineNumbers(in: view.bounds) { _, _, baseline in result.append(baseline) }
                return result
            }
            let initial = try baselines()
            view.insertNewline(nil)
            let withNewline = try baselines()
            guard initial.count == 2, withNewline.count == 3 else {
                XCTFail("Expected two source rows before Return and three after")
                continue
            }
            XCTAssertEqual(withNewline[1], initial[1], accuracy: 1, "existing blank row")
            XCTAssertEqual(withNewline[2] - withNewline[1], initial[1] - initial[0], accuracy: 1, "new blank row")

            view.insertText("x", replacementRange: view.selectedRange())
            XCTAssertEqual(try XCTUnwrap(baselines().last), withNewline[2], accuracy: 1, "first character")
        }
    }

    func testSourceGutterLeavesRoomToWrapInANarrowPaneAtMaximumFontSize() throws {
        let (editor, coordinator) = makeSourceEditor(String(repeating: "word ", count: 20))
        defer { withExtendedLifetime(coordinator) {} }
        let container = editor.container
        editor.window.setContentSize(NSSize(width: 210, height: 440))
        editor.window.layoutIfNeeded()
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: EditorRenderSettings.fontSizeRange.upperBound,
            lineHeightMultiple: 1.18
        )
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        XCTAssertGreaterThanOrEqual(textContainer.size.width, 105)
    }

    private func makeSourceEditor(_ text: String) -> (MarkdownTextViewFocusedEditor, MarkdownEditorCoordinator) {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        var source = text
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        container.textView.delegate = coordinator
        editor.window.layoutIfNeeded()
        container.sourceCodeMode = true
        container.updateText(text)
        container.textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.textView.layoutManager?.delegate = container.spellCheckLayoutDelegate
        return (editor, coordinator)
    }

    private func caret(in editor: MarkdownTextViewFocusedEditor) throws -> NSRect {
        let view = editor.container.textView
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
        view.scrollRangeToVisible(view.selectedRange())
        let screenRect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
        return view.convert(editor.window.convertFromScreen(screenRect), from: nil)
    }

    private func glyphRect(at offset: Int, in view: MarkdownTextView) throws -> NSRect {
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let glyph = manager.glyphIndexForCharacter(at: offset)
        let row = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return NSRect(
            x: view.textContainerOrigin.x + row.minX + manager.location(forGlyphAt: glyph).x,
            y: view.textContainerOrigin.y + row.minY,
            width: 0,
            height: row.height
        )
    }
}
