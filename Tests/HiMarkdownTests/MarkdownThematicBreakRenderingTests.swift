import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownThematicBreakRenderingTests: XCTestCase {
    private let source = "Above\n\n---\n\nBelow"

    private var thematicBreakRange: NSRange {
        (source as NSString).range(of: "---")
    }

    func testConcealedThematicBreakUsesClearForeground() {
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let color = rendered.attribute(
            .foregroundColor,
            at: thematicBreakRange.location,
            effectiveRange: nil
        ) as? NSColor

        XCTAssertEqual(color, .clear)
    }

    func testThematicBreakStaysFrozenWhenCaretOnIt() {
        // The rule is the identity (painted from the block list), so the literal
        // `---` never reveals on caret — a click on the rule can't pop the line
        // to full height and jolt the page. The source carries the frozen-markup
        // tag so the caret steps out of the line.
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: thematicBreakRange.location, length: 0)]
        )
        let color = rendered.attribute(
            .foregroundColor,
            at: thematicBreakRange.location,
            effectiveRange: nil
        ) as? NSColor
        XCTAssertEqual(color, .clear, "the thematic break stays concealed even with the caret on it")

        let frozen = rendered.attribute(
            .hiMarkdownFrozenBlockMarkup,
            at: thematicBreakRange.location,
            effectiveRange: nil
        ) as? Bool
        XCTAssertEqual(frozen, true, "the rule's source is frozen so the caret snaps out of it")
    }

    func testRenderedStringPreservesThematicBreakSource() {
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )

        XCTAssertEqual(rendered.string, source)
    }

    func testConcealedThematicBreakIsLocatableFromBlockList() {
        // Rule drawing is block-list driven (see `drawBlockListThematicBreaks`),
        // not attribute-marked, so the block list must contain a
        // `.thematicBreak` block whose source range covers the `---`.
        let document = MarkdownParser().parse(source)
        let breakBlocks = document.blocks.filter { $0.kind == .thematicBreak }
        XCTAssertEqual(breakBlocks.count, 1)
        XCTAssertTrue(NSLocationInRange(thematicBreakRange.location, breakBlocks[0].sourceRange))
    }
}
