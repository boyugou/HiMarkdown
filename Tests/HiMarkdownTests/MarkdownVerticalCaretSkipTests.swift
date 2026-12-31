import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Up/Down arrow (and Shift+Up/Down) must not park the caret/selection endpoint
/// inside a concealed heading/quote/list marker run (which renders at ~0.01 pt),
/// where typing would silently rewrite the invisible markup. A vertical move
/// lands on the line it moved to, at the content start.
@MainActor
final class MarkdownVerticalCaretSkipTests: XCTestCase {
    private func laidOut(_ s: String) throws -> MarkdownTextView {
        let editor = makeMarkdownTextViewFocusedEditor()
        let tv = editor.container.textView
        tv.frame = NSRect(x: 0, y: 0, width: 700, height: 400)
        tv.textContainer?.size = NSSize(width: 660, height: 1_000_000)
        editor.container.updateText(s)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(tv.layoutManager).ensureLayout(for: try XCTUnwrap(tv.textContainer))
        return tv
    }

    func testMoveDownIntoHeadingLandsOnContentStart() throws {
        let tv = try laidOut("para\n# Head\nbody\n")   // #=5 space=6 H=7
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.moveDown(nil)
        XCTAssertEqual(
            tv.selectedRange().location,
            7,
            "moveDown skips the concealed `# ` marker onto the heading content"
        )
    }

    func testMoveUpIntoHeadingLandsOnContentStart() throws {
        let tv = try laidOut("para\n# Head\nbody\n")   // body starts at 12
        tv.setSelectedRange(NSRange(location: 12, length: 0))
        tv.moveUp(nil)
        XCTAssertEqual(tv.selectedRange().location, 7, "moveUp lands on the heading content, not the line above it")
    }

    func testMoveDownIntoQuoteLandsOnContentStart() throws {
        let tv = try laidOut("para\n> quote\nx\n")     // >=5 space=6 q=7
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.moveDown(nil)
        XCTAssertEqual(
            tv.selectedRange().location,
            7,
            "moveDown skips the concealed `> ` marker onto the quote content"
        )
    }

    func testMoveUpIntoBulletLandsOnContentStart() throws {
        let tv = try laidOut("- item\nbody\n")          // -=0 space=1 i=2 ; body at 7
        tv.setSelectedRange(NSRange(location: 7, length: 0))
        tv.moveUp(nil)
        XCTAssertEqual(tv.selectedRange().location, 2, "moveUp skips the concealed `- ` marker onto the list content")
    }

    func testShiftDownIntoHeadingDoesNotRestEndpointBetweenMarkerGlyphs() throws {
        let tv = try laidOut("x\n# Head\n")             // #=2 space=3 H=4
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.moveDownAndModifySelection(nil)
        XCTAssertNotEqual(
            NSMaxRange(tv.selectedRange()),
            3,
            "the growing endpoint must not rest between `#` and the space"
        )
    }

    func testOneArrowReachesTheVisibleCodeRowAndWritingKeepsBothFences() throws {
        for newline in ["\n", "\r\n", "\r"] {
            for template in [
                "A\n~~~swift\n123\n~~~\nBelow",
                "Before\n\n~~~\n123\n~~~\n\nBelow",
                "1. ~~~\n   123\n   ~~~\n2. 你好",
                "A\n> ~~~\n> 123\n> ~~~\nBelow"
            ] {
                let source = template.replacingOccurrences(of: "\n", with: newline)
                let text = source as NSString
                let row = text.range(of: "123")
                let view = try laidOut(source)
                view.setSelectedRange(NSRange(location: text.length, length: 0))
                view.moveUp(nil)
                let caret = view.selectedRange()
                XCTAssertTrue((row.location...NSMaxRange(row)).contains(caret.location), "\(caret) in \(source)")
                view.insertText("9", replacementRange: NSRange(location: NSNotFound, length: 0))
                XCTAssertEqual(view.string, text.replacingCharacters(in: caret, with: "9"))
                XCTAssertTrue(view.string.contains("~~~" + newline), source)
            }
        }
    }

    func testMoveUpImmediatelyAfterTypingBelowCodeKeepsTheHiddenCloser() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        var text = "~~~\n123\n~~~\nBody"
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        view.delegate = coordinator
        editor.container.updateText(text)
        view.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        let here = NSRange(location: NSNotFound, length: 0)
        view.insertText("x", replacementRange: here)
        view.moveUp(nil)
        let location = view.selectedRange().location
        XCTAssertTrue((4...7).contains(location), "\(location)")
        view.insertText("9", replacementRange: here)
        XCTAssertTrue(view.string.hasSuffix("\n~~~\nBodyx"), view.string)
    }

    func testVerticalAndHorizontalArrowsCrossOnlyHiddenRows() throws {
        let source = "A\n\n~~~swift\n123\n~~~\n\nB"
        let text = source as NSString
        let row = text.range(of: "123")
        let below = text.range(of: "B").location
        let view = try laidOut(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.moveDown(nil)
        XCTAssertEqual(view.selectedRange().location, row.location)
        view.moveDown(nil)
        XCTAssertTrue((below...text.length).contains(view.selectedRange().location))
        view.setSelectedRange(NSRange(location: row.location, length: 0))
        view.moveLeft(nil)
        XCTAssertEqual(view.selectedRange().location, 1)
        view.moveRight(nil)
        XCTAssertEqual(view.selectedRange().location, row.location)
        view.setSelectedRange(NSRange(location: NSMaxRange(row), length: 0))
        view.moveRight(nil)
        XCTAssertEqual(view.selectedRange().location, below)
        view.moveLeft(nil)
        XCTAssertEqual(view.selectedRange().location, NSMaxRange(row))
    }

    func testAnEmptyCodeRowIsAPlaceToWriteFromEitherEdge() throws {
        let source = "A\n~~~\n\n~~~\nB"
        let view = try laidOut(source)
        XCTAssertEqual(view.codeFenceContentRedirect(forCharacterIndex: 3), 6)
        XCTAssertEqual(view.codeFenceContentRedirect(forCharacterIndex: 9), 6)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        view.moveUp(nil)
        XCTAssertEqual(view.selectedRange().location, 6)
        view.insertText("7", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.string, "A\n~~~\n7\n~~~\nB")
    }

    func testArrowsFindCodeAtTheOpeningEdgeAndProseAfterTheClosingEdge() throws {
        let source = "~~~\n123\n~~~"
        let view = try laidOut(source)
        view.setSelectedRange(NSRange(location: 4, length: 0))
        view.moveLeft(nil)
        XCTAssertEqual(view.selectedRange().location, 4)
        view.setSelectedRange(NSRange(location: 7, length: 0))
        view.moveRight(nil)
        XCTAssertEqual(view.selectedRange().location, source.utf16.count)
        XCTAssertEqual(view.string, source)
        view.moveLeft(nil)
        XCTAssertEqual(view.selectedRange().location, 7)
        let next = try laidOut(source + "\n")
        next.setSelectedRange(NSRange(location: 7, length: 0))
        next.moveRight(nil)
        XCTAssertEqual(next.selectedRange().location, source.utf16.count + 1)
    }
}
