import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `[toc]` renders in place as a nested heading list (a `MarkdownTableOfContentsGlyph`
/// installed on the `[toc]` carrier; the text view paints and hit-tests it).
final class MarkdownTableOfContentsRenderingTests: XCTestCase {
    func testTocRendersAsNestedHeadingListGlyph() {
        let source = "[toc]\n\n# First\n\n## Second\n\n### Third\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let tocLoc = (source as NSString).range(of: "[toc]").location
        let glyph = rendered.attribute(
            .hiMarkdownTableOfContents,
            at: tocLoc,
            effectiveRange: nil
        ) as? MarkdownTableOfContentsGlyph

        XCTAssertNotNil(glyph, "[toc] should install a table-of-contents glyph")
        XCTAssertEqual(glyph?.entries.map(\.title), ["First", "Second", "Third"])
        XCTAssertEqual(glyph?.entries.map(\.level), [1, 2, 3])
        XCTAssertEqual(glyph?.entries.first?.sourceLocation, (source as NSString).range(of: "# First").location)
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testLongTocTitlesReserveRoomForEveryLine() throws {
        let long = String(repeating: "A long walk along the shore ", count: 6).trimmingCharacters(in: .whitespaces)
        let source = "[toc]\n\n# First\n\n## \(long)\n\n## **Bold** `code_name`\n"
        func glyph(width: CGFloat) throws -> MarkdownTableOfContentsGlyph {
            try XCTUnwrap(MarkdownAttributeRenderer().render(source, width: width).attribute(
                .hiMarkdownTableOfContents, at: 0, effectiveRange: nil
            ) as? MarkdownTableOfContentsGlyph)
        }
        let narrow = try glyph(width: 320)
        XCTAssertEqual(narrow.entries.map(\.title), ["First", long, "Bold code_name"])
        XCTAssertEqual(narrow.rows.map(\.wraps), [false, true, false])
        XCTAssertEqual(narrow.rows[0].frame.height, narrow.rows[2].frame.height)
        XCTAssertGreaterThan(narrow.rows[1].frame.height, narrow.rows[0].frame.height * 2)
        XCTAssertEqual(narrow.rows[1].frame.maxY, narrow.rows[2].frame.minY)
        XCTAssertLessThan(narrow.rows[2].frame.maxY, narrow.drawSize.height)
        XCTAssertEqual(narrow.rows(from: narrow.rows[1].frame.midY, to: narrow.rows[1].frame.midY + 1).count, 1)
        XCTAssertLessThan(try glyph(width: 3000).drawSize.height, narrow.drawSize.height)
    }

    func testTocIncludesSetextHeadings() {
        // Setext headings carry their title in the text line, not after the
        // markup (markupRange is the underline), so they were dropped from the
        // inline [toc] while the outline/export kept them.
        let source = "[toc]\n\nAlpha\n=====\n\nBeta\n----\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let tocLoc = (source as NSString).range(of: "[toc]").location
        let glyph = rendered.attribute(
            .hiMarkdownTableOfContents,
            at: tocLoc,
            effectiveRange: nil
        ) as? MarkdownTableOfContentsGlyph
        XCTAssertEqual(glyph?.entries.map(\.title), ["Alpha", "Beta"])
        XCTAssertEqual(glyph?.entries.map(\.level), [1, 2])
    }

    func testTocExcludesClosingAtxMarkerWithoutOverStripping() {
        // The parser's contentRange already drops a space-preceded closing run,
        // so a literal trailing `#` in the title survives (no manual strip).
        let source = "[toc]\n\n## Section ##\n\n### C#\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let tocLoc = (source as NSString).range(of: "[toc]").location
        let glyph = rendered.attribute(
            .hiMarkdownTableOfContents,
            at: tocLoc,
            effectiveRange: nil
        ) as? MarkdownTableOfContentsGlyph
        XCTAssertEqual(glyph?.entries.map(\.title), ["Section", "C#"])
    }

    func testTocWithoutHeadingsFallsBackToDirectiveStyling() {
        let source = "[toc]\n\nJust prose, no headings here.\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let tocLoc = (source as NSString).range(of: "[toc]").location
        XCTAssertNil(
            rendered.attribute(.hiMarkdownTableOfContents, at: tocLoc, effectiveRange: nil),
            "with no headings, [toc] keeps the plain directive styling (no TOC glyph)"
        )
        XCTAssertEqual(rendered.string, source)
    }
}
