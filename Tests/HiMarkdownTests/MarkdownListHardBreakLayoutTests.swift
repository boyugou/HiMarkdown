import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownListHardBreakLayoutTests: XCTestCase {
    func testNestedOrderedListHardBreakHasAVisibleCaretBeforeTyping() throws {
        try assertContinuationGeometry(
            initial: "# List soft break QA\n1. Phase A\n   1. Phase B\n      1. B child\n2. Phase C",
            newline: "\n", indent: 6
        )
    }

    func testTaskAndBulletHardBreaksShareTheSameGeometry() throws {
        try assertContinuationGeometry(
            initial: "- [ ] Phase B\r\n      - B child", newline: "\r\n", indent: 6
        )
        try assertContinuationGeometry(
            initial: "- Phase B\n  - B child", newline: "\n", indent: 2
        )
    }

    func testHardBreakAtTheEndOfADocumentKeepsTheCaretVisible() throws {
        try assertContinuationGeometry(initial: "1. Phase B", newline: "\n", indent: 3)
    }

    func testEditingTheHardBreakMarkerRefreshesTheNextRowInALongDocument() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container
        let view = editor.textView
        var source = "- Phase B" + "\\" + "\n  \n- B child\n\n"
            + String(repeating: "A paragraph elsewhere in the document.\n\n", count: 150)
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.window.layoutIfNeeded()
        editor.updateText(source)
        let storage = try XCTUnwrap(view.textStorage)
        let marker = NSRange(location: "- Phase B".utf16.count, length: 1)
        view.setSelectedRange(NSRange(location: marker.location, length: 0))
        editor.applyMarkdownRendering(preservingSelection: true)

        func blankSeparator() -> Any? {
            let blank = (source as NSString).range(of: "\n  \n").location + 1
            return storage.attribute(.hiMarkdownParagraphSeparatorBlank, at: blank, effectiveRange: nil)
        }
        XCTAssertNil(blankSeparator())

        view.insertText("", replacementRange: marker)
        editor.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNotNil(blankSeparator())

        view.insertText("\\", replacementRange: NSRange(location: marker.location, length: 0))
        editor.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNil(blankSeparator())
    }

    private func assertContinuationGeometry(initial: String, newline: String, indent: Int) throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        var source = initial
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        editor.window.layoutIfNeeded()
        container.updateText(source)
        let manager = try XCTUnwrap(view.layoutManager)
        let textContainer = try XCTUnwrap(view.textContainer)
        let fixture = source as NSString
        let parent = fixture.range(of: "Phase B")
        let parentEnd = NSMaxRange(parent)
        let initialCaret = NSRange(location: parentEnd, length: 0)
        view.setSelectedRange(initialCaret)
        container.applyMarkdownRendering(preservingSelection: true)
        manager.ensureLayout(for: textContainer)

        func glyph(for text: String) -> Int {
            manager.glyphIndexForCharacter(at: (source as NSString).range(of: text).location)
        }
        func row(for glyph: Int) -> NSRect {
            manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        let hasChild = initial.contains("B child")
        func childRowY() -> CGFloat? {
            hasChild ? row(for: glyph(for: "B child")).minY : nil
        }
        let childBefore = childRowY()
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
            windowNumber: editor.window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ))
        view.keyDown(with: event)
        container.applyMarkdownRendering(preservingSelection: true)
        manager.ensureLayout(for: textContainer)

        let insertion = "  " + newline + String(repeating: " ", count: indent)
        let afterBreak = fixture.replacingCharacters(in: initialCaret, with: insertion)
        let expectedCaret = NSRange(location: parentEnd + insertion.utf16.count, length: 0)
        XCTAssertEqual(source, afterBreak)
        XCTAssertEqual(view.selectedRange(), expectedCaret)
        let blankGlyph = manager.glyphIndexForCharacter(at: min(expectedCaret.location, view.string.utf16.count - 1))
        XCTAssertGreaterThan(row(for: blankGlyph).height, 10)
        let caretBefore = view.firstRect(forCharacterRange: expectedCaret, actualRange: nil)
        XCTAssertGreaterThan(caretBefore.height, 10)
        let parentRect = view.firstRect(
            forCharacterRange: NSRange(location: parent.location, length: 0),
            actualRange: nil
        )
        XCTAssertEqual(caretBefore.minX, parentRect.minX, accuracy: 1.5, initial)
        let childAfterBreak = childRowY()
        if let childBefore, let childAfterBreak {
            XCTAssertGreaterThan(childAfterBreak - childBefore, 10)
        }

        view.insertText("X", replacementRange: expectedCaret)
        container.applyMarkdownRendering(preservingSelection: true)
        manager.ensureLayout(for: textContainer)

        XCTAssertEqual(source, (afterBreak as NSString).replacingCharacters(in: expectedCaret, with: "X"))
        if let childAfterBreak, let childAfterTyping = childRowY() {
            XCTAssertEqual(childAfterTyping, childAfterBreak, accuracy: 1)
        }
        let insertedCharacter = NSRange(location: expectedCaret.location, length: 0)
        let insertionRect = view.firstRect(forCharacterRange: insertedCharacter, actualRange: nil)
        XCTAssertEqual(insertionRect.minX, caretBefore.minX, accuracy: 1)
        XCTAssertEqual(insertionRect.midY, caretBefore.midY, accuracy: 1)
    }
}
