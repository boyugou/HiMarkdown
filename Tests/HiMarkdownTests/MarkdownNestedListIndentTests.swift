import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Regression guard: nested list items must visually step in. The paragraph
/// indent has to be applied to the line's FIRST character (the marker prefix),
/// because TextKit takes a paragraph's attributes from its first glyph — apply
/// it only to the content range and `firstLineHeadIndent` is silently ignored,
/// so every nesting level renders flush-left (the bug this guards).
final class MarkdownNestedListIndentTests: XCTestCase {
    private func headIndent(at location: Int, in rendered: NSAttributedString) -> CGFloat? {
        (rendered.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?
            .firstLineHeadIndent
    }

    func testNestedBulletsStepInByDepth() {
        let source = "- First bullet\n  - Nested bullet\n    - Deeper bullet\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)

        // First character of each line is the start of the (concealed) marker
        // prefix. Indent is read there because that is the paragraph's anchor.
        let firstIndent = headIndent(at: 0, in: rendered)
        let nestedIndent = headIndent(at: ns.range(of: "  - Nested").location, in: rendered)
        let deeperIndent = headIndent(at: ns.range(of: "    - Deeper").location, in: rendered)

        XCTAssertNotNil(firstIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertNotNil(deeperIndent)
        // Each level must indent strictly more than its parent.
        XCTAssertGreaterThan(nestedIndent ?? 0, firstIndent ?? 0, "nested bullet did not step in past the top level")
        XCTAssertGreaterThan(
            deeperIndent ?? 0,
            nestedIndent ?? 0,
            "deeper bullet did not step in past the nested level"
        )
    }

    func testUnorderedListWrapsWithHangingIndent() {
        // A wrapped continuation line must hang under the item text (headIndent
        // greater than the first-line indent), not slide back under the bullet.
        let source = "- A bullet item\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let style = rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertNotNil(style)
        XCTAssertGreaterThan(
            style?.headIndent ?? 0,
            style?.firstLineHeadIndent ?? 0,
            "unordered list wrapped lines should hang under the text, not under the bullet"
        )
    }

    func testDefinitionDescriptionIsIndented() {
        // The `: description` line must indent under its term; the indent has to
        // reach the line's first glyph (the `:` marker), not just the content.
        let source = "Term\n: The description\n"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let indent = headIndent(at: ns.range(of: ": The").location, in: rendered)
        XCTAssertNotNil(indent)
        XCTAssertGreaterThan(indent ?? 0, 0, "definition description did not indent")
    }

    func testNestedTaskAndOrderedItemsStepIn() {
        let bulletThenTask = "- Item\n  - [ ] Nested task\n"
        let nsTask = bulletThenTask as NSString
        let renderedTask = MarkdownAttributeRenderer().render(bulletThenTask, width: 700)
        XCTAssertGreaterThan(
            headIndent(at: nsTask.range(of: "  - [ ]").location, in: renderedTask) ?? 0,
            headIndent(at: 0, in: renderedTask) ?? 0,
            "nested task item did not step in"
        )

        let ordered = "1. Item\n   1. Nested\n"
        let nsOrdered = ordered as NSString
        let renderedOrdered = MarkdownAttributeRenderer().render(ordered, width: 700)
        XCTAssertGreaterThan(
            headIndent(at: nsOrdered.range(of: "   1. Nested").location, in: renderedOrdered) ?? 0,
            headIndent(at: 0, in: renderedOrdered) ?? 0,
            "nested ordered item did not step in"
        )
    }
}
