import AppKit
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
}
