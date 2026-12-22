import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Where marks, tables, and contents lists are drawn when the text starts at the right edge.
@MainActor
final class MarkdownRightToLeftLayoutTests: XCTestCase {
    private let hello = "\u{645}\u{631}\u{62D}\u{628}\u{627}"
    private let shalom = "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"

    private func makeEditor(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller
    }

    private func column(of view: UITextView) -> (left: CGFloat, right: CGFloat) {
        let left = view.textContainerInset.left
        return (left, left + view.textContainer.size.width)
    }

    func testATaskIsCompletedByATapAtTheRight() throws {
        let view = makeEditor("- [ ] \(hello)\n\n- [ ] Task\n").textView
        let (left, right) = column(of: view)
        let source = view.text as NSString
        let marker = source.range(of: "- [ ] Task").location
        let span = try XCTUnwrap((marker..<(marker + 5)).compactMap { index in
            view.textStorage.attribute(.hiMarkdownCheckboxGlyph, at: index, effectiveRange: nil)
                .flatMap { _ in view.layoutManager.reservedSpan(forCharacterAt: index) }
        }.first)
        let offset = span.minX + span.width / 2
        XCTAssertLessThan(offset, 60)
        for (text, x) in [("Task", left + offset), (hello, right - offset)] {
            let location = source.range(of: text).location
            let glyph = view.layoutManager.glyphIndexForCharacter(at: location)
            let line = view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let y = line.midY + view.textContainerInset.top
            let hit = try XCTUnwrap(view.checkboxGlyphIndex(at: CGPoint(x: x, y: y)), text)
            XCTAssertEqual(
                source.lineRange(for: NSRange(location: hit, length: 0)),
                source.lineRange(for: NSRange(location: location, length: 0))
            )
            XCTAssertNil(view.checkboxGlyphIndex(at: CGPoint(x: left + right - x, y: y)))
        }
    }

    func testATableStartsAtTheRight() throws {
        let controller = makeEditor("| \(hello) | B |\n| --- | --- |\n| 1 | \(shalom) |\n")
        let first = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        let second = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertGreaterThan(first.cellRect.minX, second.cellRect.midX)
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: second.cellRect.midX, y: second.cellRect.midY)))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(field.text, shalom)
        XCTAssertEqual(field.textAlignment, .right)
    }

    func testAContentsListStartsEachTitleAtItsOwnSide() {
        let view = makeEditor("[toc]\n\n# \(hello)\n\n## \(shalom)\n\n## Two\n").textView
        let (left, right) = column(of: view)
        let rows = view.tableOfContentsRowDrawItems()
        XCTAssertEqual(rows.map(\.row.startsAtRight), [true, true, false])
        let indent = rows[2].rect.minX - left
        XCTAssertGreaterThan(indent, 5)
        XCTAssertEqual(rows[0].rect.maxX, right, accuracy: 2)
        XCTAssertEqual(rows[1].rect.maxX, right - indent, accuracy: 2)
    }
}
