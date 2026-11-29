import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

/// Nested list items should indent progressively by nesting depth: a deeper
/// item carries a larger paragraph `headIndent` than its parent, so the text
/// steps in visually. Depth is derived from leading
/// whitespace before the list marker; this parser surfaces list items at
/// depths 0 and 1 (deeper indentation becomes an indented code block), so the
/// tests compare a top-level item against a one-level-nested item.
final class MarkdownNestedListRenderingTests: XCTestCase {
    private func headIndent(in rendered: NSAttributedString, at location: Int) -> CGFloat? {
        let style = rendered.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
        return style?.headIndent
    }

    func testUnorderedNestingIncreasesHeadIndent() {
        let source = "- a\n  - b\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let topIndent = headIndent(in: rendered, at: ns.range(of: "a").location)
        let nestedIndent = headIndent(in: rendered, at: ns.range(of: "b").location)

        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!)
    }

    func testOrderedNestingIncreasesHeadIndent() {
        let source = "1. x\n   1. y\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let topIndent = headIndent(in: rendered, at: ns.range(of: "x").location)
        let nestedIndent = headIndent(in: rendered, at: ns.range(of: "y").location)

        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!)
    }

    func testTaskListNestingIncreasesHeadIndent() {
        let source = "- [ ] task\n  - [ ] nested\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let topIndent = headIndent(in: rendered, at: ns.range(of: "task").location)
        let nestedIndent = headIndent(in: rendered, at: ns.range(of: "nested").location)

        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!)
    }

    func testNonListParagraphHasNoListIndentation() {
        let source = "Plain paragraph\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let style = rendered.attribute(
            .paragraphStyle,
            at: ns.range(of: "Plain").location,
            effectiveRange: nil
        ) as? NSParagraphStyle

        // A non-list paragraph carries no list paragraph style (or one with no
        // head indent), so it is never indented like a list item.
        XCTAssertEqual(style?.headIndent ?? 0, 0)
    }

    func testRenderedStringEqualsSource() {
        let source = "- a\n  - b\n1. x\n   1. y\n- [ ] task\n  - [ ] nested\nPlain\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        XCTAssertEqual(rendered.string, source)
    }
}
