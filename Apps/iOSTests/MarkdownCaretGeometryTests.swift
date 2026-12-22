import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownCaretGeometryTests: XCTestCase {
    private func makeView(_ source: String)
        -> (controller: MarkdownEditorController, view: MarkdownTextView, window: UIWindow) {
        let controller = MarkdownEditorController()
        controller.source = source
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 1200))
        controller.textView.frame = window.bounds
        window.addSubview(controller.textView)
        window.isHidden = false
        controller.applyRendering(preservingSelection: true)
        controller.textView.layoutIfNeeded()
        return (controller, controller.textView, window)
    }

    private func caret(_ view: MarkdownTextView, at offset: Int) throws -> CGRect {
        try view.caretRect(for: XCTUnwrap(view.position(from: view.beginningOfDocument, offset: offset)))
    }

    /// The drawn text runs from its font's ascender to its descender around the
    /// baseline, whatever space the paragraph has around it.
    func testTheCaretCoversTheTextOfItsLine() throws {
        let source = "# One\n\nText\n\n### Three\n\n- item\n\n> quote\n\nlong enough to wrap onto a second line on a phone, surely\n"
        let (_, view, _) = makeView(source)
        for word in ["One", "Text", "Three", "item", "quote", "long", "surely"] {
            let index = (source as NSString).range(of: word).location
            let glyph = view.layoutManager.glyphIndexForCharacter(at: index)
            let line = view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = view.textContainerInset.top + line.minY + view.layoutManager.location(forGlyphAt: glyph).y
            let font = try XCTUnwrap(view.textStorage.attribute(.font, at: index, effectiveRange: nil) as? UIFont)
            for offset in [index, index + 2] {
                let caret = try caret(view, at: offset)
                XCTAssertEqual(caret.minY, baseline - font.ascender, accuracy: 1.5, "top beside \(word)")
                XCTAssertEqual(caret.maxY, baseline - font.descender, accuracy: 1.5, "bottom beside \(word)")
            }
        }
    }

    func testTheCaretBeforeAConcealedHeadingMarkerIsAsTallAsTheHeading() throws {
        let (_, view, _) = makeView("# One\n\nText")
        XCTAssertEqual(try caret(view, at: 0), try CGRect(
            x: caret(view, at: 0).minX, y: caret(view, at: 3).minY,
            width: caret(view, at: 3).width, height: caret(view, at: 3).height
        ))
    }

    func testTheCaretOfADrawnTableStaysAtItsTopWithTheHeightOfText() throws {
        let source = "Text\n\n| A | B |\n| --- | --- |\n| c | d |\n| e | f |\n\nEnd"
        let (_, view, _) = makeView(source)
        let index = (source as NSString).range(of: "| A").location
        let glyph = view.layoutManager.glyphIndexForCharacter(at: index)
        let line = view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let caret = try caret(view, at: index)
        XCTAssertGreaterThan(line.height, 80, "the table is drawn on this line")
        XCTAssertLessThan(caret.height, 30)
        XCTAssertLessThan(caret.minY, view.textContainerInset.top + line.minY + 10)
    }

    func testTheCaretOnAnEmptyLineMatchesTheTextTypedThere() throws {
        for source in ["Text\n\n", "# Title\n", "Title\n===\n", ""] {
            let (controller, view, window) = makeView(source)
            defer { window.isHidden = true }
            view.selectedRange = NSRange(location: (source as NSString).length, length: 0)
            controller.applyRendering(preservingSelection: true)
            view.layoutIfNeeded()
            let empty = view.caretRect(for: view.endOfDocument)
            view.insertText("A")
            controller.applyRendering(preservingSelection: true)
            view.layoutIfNeeded()
            let typed = view.caretRect(for: view.endOfDocument)
            XCTAssertEqual(empty.minY, typed.minY, accuracy: 1, source)
            XCTAssertEqual(empty.height, typed.height, accuracy: 1, source)
        }
    }
}
