import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The editor's TextKit 1 layout manager is non-contiguous, so a query far from the last edit
/// lays out only what it asks for. The risk of that mode is a caret that does not scroll into
/// view, or a document whose height is wrong, after a far jump.
@MainActor
final class MarkdownNonContiguousLayoutTests: XCTestCase {
    private func makeWindowedContainer(byteCount: Int) -> (MarkdownTextViewContainer, NSWindow, String) {
        let source = LargeMarkdownFixture.make(byteCount: byteCount)
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let window = NSWindow(
            contentRect: container.frame,
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        window.orderFront(nil)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return (container, window, source)
    }

    func testTheLayoutManagerIsNonContiguousFromTheMomentItIsCreated() throws {
        let container = MarkdownTextViewContainer()
        let manager = try XCTUnwrap(container.textView.layoutManager)
        XCTAssertTrue(manager.allowsNonContiguousLayout)
    }

    func testAFarJumpScrollsTheCaretIntoViewAndTheDocumentKeepsItsHeight() throws {
        let (container, window, source) = makeWindowedContainer(byteCount: 200_000)
        defer { window.orderOut(nil) }
        let textView = container.textView
        let manager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        let length = (source as NSString).length

        for target in [length - 10, 0, length / 2, length - 10] {
            // An edit at the opposite end leaves layout invalid across the gap.
            let editLocation = target < length / 2 ? length - 10 : 5
            textView.textStorage?.replaceCharacters(in: NSRange(location: editLocation, length: 0), with: "x")
            textView.textStorage?.replaceCharacters(in: NSRange(location: editLocation, length: 1), with: "")

            textView.setSelectedRange(NSRange(location: target, length: 0))
            textView.scrollRangeToVisible(NSRange(location: target, length: 0))

            let glyphRange = manager.glyphRange(
                forCharacterRange: NSRange(location: target, length: 0),
                actualCharacterRange: nil
            )
            let caretRect = manager.boundingRect(
                forGlyphRange: NSRange(location: glyphRange.location, length: max(glyphRange.length, 1)),
                in: textContainer
            )
            let caretInView = caretRect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
            XCTAssertTrue(
                textView.visibleRect.insetBy(dx: -2, dy: -2).intersects(caretInView),
                "caret at \(target) is not in the visible rect \(textView.visibleRect) (caret rect \(caretInView))"
            )
        }

        // The text view must be tall enough for the whole document, not just what was laid out.
        manager.ensureLayout(for: textContainer)
        XCTAssertGreaterThan(textView.frame.height, 2000, "a 200 KB document is many screens tall")
    }
}
