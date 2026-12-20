import XCTest
@testable import MarkdownCore
@testable import MarkdownRender

/// A thematic break (`---`/`***`/`___`) is a frozen-presentation block: the
/// rendered rule stays drawn even when the caret is on it, instead of revealing
/// the bare markers and making the line vanish on click. (`drawBlockListThematicBreaks`
/// paints the rule only while the block's visibility is `.concealed`.)
final class MarkdownThematicBreakFrozenTests: XCTestCase {
    private func thematicBreakBlock(_ source: String) -> MarkdownBlock {
        MarkdownAttributeRenderer().parse(source).blocks.first { $0.kind == .thematicBreak }!
    }

    func testRuleStaysConcealedWhenCaretIsOnIt() {
        let source = "Above.\n\n---\n\nBelow.\n"
        let rule = thematicBreakBlock(source)
        let caretOnRule = MarkupVisibilityPolicy(activeRanges: [NSRange(
            location: rule.sourceRange.location,
            length: 0
        )])
        XCTAssertEqual(
            caretOnRule.visibility(for: rule),
            .concealed,
            "the rule must stay concealed (so it keeps drawing) when clicked"
        )
        XCTAssertEqual(caretOnRule.revealClass(for: rule), .frozenPresentation)
    }

    func testRuleStaysConcealedWhenSelectionCoversIt() {
        let source = "Above.\n\n***\n\nBelow.\n"
        let rule = thematicBreakBlock(source)
        let selected = MarkupVisibilityPolicy(activeRanges: [rule.sourceRange])
        XCTAssertEqual(
            selected.visibility(for: rule),
            .concealed,
            "selecting the rule (to delete it) keeps it drawn rather than flipping to raw markers"
        )
    }
}
