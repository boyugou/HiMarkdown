import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

/// The empty line between two paragraphs is their distance on the page. Text typed there would join
/// them, so no caret stands in it.
@MainActor
final class MarkdownGapCaretTests: XCTestCase {
    private func controller(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        controller.textView.layoutManager.ensureLayout(for: controller.textView.textContainer)
        return controller
    }

    private func lineRect(at location: Int, in view: MarkdownTextView) -> CGRect {
        view.layoutManager.lineFragmentRect(
            forGlyphAt: view.layoutManager.glyphIndexForCharacter(at: location), effectiveRange: nil
        ).offsetBy(dx: view.textContainerInset.left, dy: view.textContainerInset.top)
    }

    func testATapBetweenTwoParagraphsMeansTheNearerOne() throws {
        for lineBreak in ["\n", "\r\n"] {
            let source = "First" + lineBreak + lineBreak + "Second" + lineBreak
            let view = controller(source).textView
            let start = (source as NSString).range(of: "Second").location
            let gap = lineRect(at: 5 + lineBreak.utf16.count, in: view)
            XCTAssertGreaterThan(gap.height, 6)
            for (y, expected) in [(gap.minY + 2, 0...5), (gap.maxY - 2, start...(start + 6))] {
                for x in [gap.minX + 1, gap.midX, gap.maxX - 1] {
                    let position = try XCTUnwrap(view.closestPosition(to: CGPoint(x: x, y: y)))
                    let offset = view.offset(from: view.beginningOfDocument, to: position)
                    XCTAssertTrue(expected.contains(offset), "\(offset) at \(x), \(y)")
                }
            }
        }
    }

    func testACaretThatMovesIntoAGapGoesOnToTheNextLine() {
        // The text view holds its controller weakly, and the controller moves the caret.
        let controller = controller("First\n\nSecond\n")
        defer { withExtendedLifetime(controller) {} }
        let view = controller.textView
        view.selectedRange = NSRange(location: 5, length: 0)
        view.selectedRange = NSRange(location: 6, length: 0)
        XCTAssertEqual(view.selectedRange, NSRange(location: 7, length: 0))
        view.selectedRange = NSRange(location: 6, length: 0)
        XCTAssertEqual(view.selectedRange, NSRange(location: 5, length: 0))
        // A selection can end there: it copies the line.
        view.selectedRange = NSRange(location: 0, length: 6)
        XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: 6))
    }

    func testTheFirstLetterInALineWhoseTextWasDeletedCanBeSeen() throws {
        let controller = controller("First\nx\nSecond\n")
        let view = controller.textView
        view.selectedRange = NSRange(location: 7, length: 0)
        view.deleteBackward()
        controller.applyRendering(preservingSelection: true)
        controller.textViewDidChangeSelection(view)
        XCTAssertEqual(view.selectedRange, NSRange(location: 6, length: 0))
        view.insertText("y")
        XCTAssertEqual(controller.source, "First\ny\nSecond\n")
        let font = try XCTUnwrap(view.textStorage.attribute(.font, at: 6, effectiveRange: nil) as? UIFont)
        XCTAssertGreaterThan(font.pointSize, 10)
    }

    func testReturnAboveAGapStartsALineThatKeepsTheCaret() {
        let controller = controller("First\n\nSecond\n")
        let view = controller.textView
        view.selectedRange = NSRange(location: 5, length: 0)
        view.insertText("\n")
        controller.applyRendering(preservingSelection: true)
        let caret = view.selectedRange
        controller.textViewDidChangeSelection(view)
        XCTAssertEqual(view.selectedRange, caret)
        view.insertText("x")
        let lines = controller.source.components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("First") && lines.contains("x") && lines.contains("Second"), controller.source)
    }
}
