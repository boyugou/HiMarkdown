import MarkdownCore
import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Where tables and contents lists are drawn in the text column.
@MainActor
final class MarkdownBlockPlacementTests: XCTestCase {
    private func layOut(_ source: String) -> MarkdownTextView {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller.textView
    }

    private func usedRect(of text: String, in view: MarkdownTextView) -> CGRect {
        let location = (view.textStorage.string as NSString).range(of: text).location
        let glyph = view.layoutManager.glyphIndexForCharacter(at: location)
        return view.layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            .offsetBy(dx: view.textContainerInset.left, dy: view.textContainerInset.top)
    }

    func testATableStartsAtTheTextEdgeWithRoomAboveAndBelow() throws {
        let source = "Before\n\n| A | B |\n| --- | --- |\n| one | two |\n\nAfter\n"
        let view = layOut(source)
        let carrier = (source as NSString).range(of: "| A")
        let glyph = try XCTUnwrap(
            view.textStorage.attribute(.hiMarkdownBlockImageGlyph, at: carrier.location, effectiveRange: nil)
                as? MarkdownBlockImageGlyph
        )
        let table = try XCTUnwrap(view.blockImageGlyphDrawRect(glyph: glyph, carrierRange: carrier))
        XCTAssertEqual(table.minX, view.textContainerInset.left, accuracy: 0.5)
        XCTAssertLessThanOrEqual(table.maxX, view.textContainerInset.left + view.textContainer.size.width + 1)
        let above = table.minY - usedRect(of: "Before", in: view).maxY
        let below = usedRect(of: "After", in: view).minY - table.maxY
        XCTAssertGreaterThanOrEqual(above, 12)
        XCTAssertGreaterThanOrEqual(below, 12)
        XCTAssertEqual(above, below, accuracy: 8, "A paragraph also has its own space after it")
    }
}
