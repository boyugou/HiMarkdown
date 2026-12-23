import AppKit
import XCTest
@testable import MarkdownRender

/// A setext heading (`Title` over `===`/`---`) renders its title in the heading
/// style with the underline line collapsed out of view — no blank band where the
/// concealed underline sits — and a multi-line title's own lines stay together.
final class MarkdownSetextHeadingRenderingTests: XCTestCase {
    func testUnderlineLineCollapsesWhenConcealed() throws {
        let source = "Title\n===\n\nBody.\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let underline = (source as NSString).range(of: "===")
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: underline.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertGreaterThan(para.maximumLineHeight, 0, "the underline carries an explicit collapsed line height")
        XCTAssertLessThan(para.maximumLineHeight, 1, "the setext underline line collapses, leaving no blank band")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testTheLinesOfATitleStayTogether() throws {
        let source = "First line\nSecond line\n===\n\nBody.\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        for line in ["First line", "Second line"] {
            let style = try XCTUnwrap(rendered.attribute(
                .paragraphStyle,
                at: ns.range(of: line).location,
                effectiveRange: nil
            ) as? NSParagraphStyle)
            XCTAssertEqual(style.paragraphSpacing, 0, line)
            XCTAssertEqual(style.paragraphSpacingBefore, 0, line)
        }
    }

    func testAtxHeadingUnchanged() throws {
        let source = "# Heading\n\nBody.\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: (source as NSString).range(of: "Heading").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertEqual(para.maximumLineHeight, 0, "an ATX heading is not collapsed (uses lineHeightMultiple, no max)")
    }
}
