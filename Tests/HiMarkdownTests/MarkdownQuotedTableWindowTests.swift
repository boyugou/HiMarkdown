import MarkdownCore
import XCTest
@testable import MarkdownRender

/// A windowed render restyles only runs that reach its window, so the quoted-table
/// pass must still install the grid when the window covers the table and must leave
/// a table outside the window alone.
final class MarkdownQuotedTableWindowTests: XCTestCase {
    private let renderer = MarkdownAttributeRenderer()
    private let source = "Intro paragraph.\n\n> | k | v |\n> | --- | --- |\n> | 1 | one |\n> | 2 | two |\n\nOutro paragraph.\n"

    private func render(restrictedTo window: NSRange?) -> NSAttributedString {
        let document = renderer.parse(source)
        return renderer.render(
            document: document,
            width: 800,
            restrictedTo: window,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
            sourceOrderedSpans: MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        )
    }

    private func gridGlyph(in rendered: NSAttributedString) -> MarkdownBlockImageGlyph? {
        var found: MarkdownBlockImageGlyph?
        rendered.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, stop in
            if let glyph = value as? MarkdownBlockImageGlyph { found = glyph; stop.pointee = true }
        }
        return found
    }

    func testWindowCoveringTheTableInstallsTheSameGridAsAFullRender() throws {
        let ns = source as NSString
        let table = NSRange(
            location: ns.range(of: "> | k").location,
            length: ns.range(of: "two |\n").upperBound - ns.range(of: "> | k").location
        )

        let full = try XCTUnwrap(gridGlyph(in: render(restrictedTo: nil)))
        let windowed = try XCTUnwrap(
            gridGlyph(in: render(restrictedTo: table)),
            "a window over the table installs its grid"
        )
        XCTAssertEqual(windowed.drawSize, full.drawSize)
    }

    func testWindowAwayFromTheTableLeavesItAlone() {
        let ns = source as NSString
        XCTAssertNil(gridGlyph(in: render(restrictedTo: ns.paragraphRange(for: ns.range(of: "Intro")))))
        XCTAssertNil(gridGlyph(in: render(restrictedTo: ns.paragraphRange(for: ns.range(of: "Outro")))))
    }

    func testWindowTouchingOnlyTheLastRowStillStylesTheWholeTable() throws {
        let ns = source as NSString
        let lastRow = ns.paragraphRange(for: ns.range(of: "> | 2 |"))

        XCTAssertNotNil(gridGlyph(in: render(restrictedTo: lastRow)), "a run that reaches the window is styled whole")
    }
}
