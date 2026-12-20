import AppKit
import XCTest
@testable import MarkdownRender

/// A setext heading (`Title` over `===`/`---`) renders its title in the heading
/// style with the underline line collapsed out of view — no blank band where the
/// concealed underline sits — and a multi-line title's own lines stay together
/// (the trailing paragraph gap lands only after the last content line).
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

    func testMultiLineTitleInteriorLinesHaveNoTrailingGap() throws {
        let source = "First line\nSecond line\n===\n\nBody.\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        // Interior content line ("First line"): no trailing paragraph gap.
        let interior = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "First line").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertEqual(interior.paragraphSpacing, 0, "interior title lines sit together, no inter-line gap")
        // Last content line ("Second line"): keeps the heading's trailing gap.
        let last = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "Second line").location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertGreaterThan(last.paragraphSpacing, 0, "the last title line keeps the heading's trailing gap")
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
        XCTAssertGreaterThan(para.paragraphSpacing, 0, "an ATX heading keeps its trailing gap")
    }
}
