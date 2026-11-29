import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkupVisibilityPolicyTests: XCTestCase {
    func testRevealsSpanMarkupWhenInsertionPointIsInsideSpan() {
        let span = MarkdownSpan(
            kind: .strong,
            sourceRange: NSRange(location: 8, length: 8),
            openingMarkupRange: NSRange(location: 8, length: 2),
            contentRange: NSRange(location: 10, length: 4),
            closingMarkupRange: NSRange(location: 14, length: 2)
        )

        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 12, length: 0)])

        XCTAssertEqual(policy.visibility(for: span), .revealed)
    }

    func testConcealsSpanMarkupWhenSelectionIsOutsideSpan() {
        let span = MarkdownSpan(
            kind: .strong,
            sourceRange: NSRange(location: 8, length: 8),
            openingMarkupRange: NSRange(location: 8, length: 2),
            contentRange: NSRange(location: 10, length: 4),
            closingMarkupRange: NSRange(location: 14, length: 2)
        )

        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 2, length: 0)])

        XCTAssertEqual(policy.visibility(for: span), .concealed)
    }

    func testRevealsBlockMarkupWhenInsertionPointIsInsideBlock() {
        let block = MarkdownBlock(
            kind: .heading(level: 1),
            sourceRange: NSRange(location: 0, length: 7),
            markupRange: NSRange(location: 0, length: 2),
            contentRange: NSRange(location: 2, length: 5)
        )

        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])

        XCTAssertEqual(policy.visibility(for: block), .revealed)
    }

    func testMathBlocksStayConcealedWhenInsertionPointIsInsideBlock() {
        let block = MarkdownBlock(
            kind: .mathBlock,
            sourceRange: NSRange(location: 0, length: 12),
            markupRange: NSRange(location: 0, length: 2),
            trailingMarkupRange: NSRange(location: 10, length: 2),
            contentRange: NSRange(location: 3, length: 6)
        )

        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])

        XCTAssertEqual(policy.visibility(for: block), .concealed)
    }

    func testMathBlockUsesFrozenPresentationRevealClass() {
        let block = MarkdownBlock(
            kind: .mathBlock,
            sourceRange: NSRange(location: 0, length: 12),
            markupRange: NSRange(location: 0, length: 2),
            trailingMarkupRange: NSRange(location: 10, length: 2),
            contentRange: NSRange(location: 3, length: 6)
        )

        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])

        XCTAssertEqual(policy.revealClass(for: block), .frozenPresentation)
        XCTAssertEqual(policy.markupRevealClass(for: block), .caretScopedMarkup)
    }

    func testHeadingAndTaskMarkersUseFrozenMarkupClass() {
        let heading = MarkdownBlock(
            kind: .heading(level: 2),
            sourceRange: NSRange(location: 0, length: 9),
            markupRange: NSRange(location: 0, length: 3),
            contentRange: NSRange(location: 3, length: 6)
        )
        let task = MarkdownBlock(
            kind: .taskListItem(isCompleted: false),
            sourceRange: NSRange(location: 10, length: 12),
            markupRange: NSRange(location: 10, length: 6),
            contentRange: NSRange(location: 16, length: 6)
        )
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])

        XCTAssertEqual(policy.revealClass(for: heading), .caretScopedSource)
        XCTAssertEqual(policy.markupRevealClass(for: heading), .frozenMarkup)
        XCTAssertEqual(policy.markupRevealClass(for: task), .frozenMarkup)
    }

    func testPlainStructuralBlocksUseCaretScopedRevealClasses() {
        let quote = MarkdownBlock(
            kind: .quote,
            sourceRange: NSRange(location: 0, length: 8),
            markupRange: NSRange(location: 0, length: 2),
            contentRange: NSRange(location: 2, length: 6)
        )
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])

        XCTAssertEqual(policy.revealClass(for: quote), .caretScopedSource)
        XCTAssertEqual(policy.markupRevealClass(for: quote), .caretScopedMarkup)
    }

    func testInlineSpansUseNamedRevealClasses() {
        let source = #"Use \*literal\* and **strong**."# + "  \nNext"
        let spans = MarkdownParser().parse(source).spans
        let escape = try! XCTUnwrap(spans.first { $0.kind == .escape })
        let hardLineBreak = try! XCTUnwrap(spans.first { $0.kind == .hardLineBreak })
        let strong = try! XCTUnwrap(spans.first { $0.kind == .strong })
        let policy = MarkupVisibilityPolicy(activeRanges: [])

        XCTAssertEqual(policy.revealClass(for: escape), .lineScopedMarkup)
        XCTAssertEqual(policy.revealClass(for: hardLineBreak), .lineScopedMarkup)
        XCTAssertEqual(policy.revealClass(for: strong), .localReveal)
    }

    func testUnifiedSpanVisibilityKeepsLineScopedMarkupBehavior() {
        let source = #"Use \*literal\* markers."# + "  \nPlain"
        let spans = MarkdownParser().parse(source).spans
        let escape = try! XCTUnwrap(spans.first { $0.kind == .escape })
        let hardLineBreak = try! XCTUnwrap(spans.first { $0.kind == .hardLineBreak })
        let editingSameLine = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 4, length: 0)])
        let editingPlainLine = MarkupVisibilityPolicy(activeRanges: [
            NSRange(location: (source as NSString).range(of: "Plain").location, length: 0)
        ])

        XCTAssertEqual(editingSameLine.visibility(for: escape, in: source), .revealed)
        XCTAssertEqual(editingSameLine.visibility(for: hardLineBreak, in: source), .revealed)
        XCTAssertEqual(editingPlainLine.visibility(for: escape, in: source), .concealed)
        XCTAssertEqual(editingPlainLine.visibility(for: hardLineBreak, in: source), .concealed)
    }

    func testRevealsHardLineBreakMarkupWhenEditingItsLine() {
        let source = "First line  \nSecond line"
        let span = MarkdownParser().parse(source).spans[0]
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: 3, length: 0)])

        XCTAssertEqual(policy.visibility(for: span, in: source), .revealed)
    }

    func testConcealsHardLineBreakMarkupWhenEditingAnotherLine() {
        let source = "First line  \nSecond line"
        let span = MarkdownParser().parse(source).spans[0]
        let secondLineLocation = (source as NSString).range(of: "Second").location
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: secondLineLocation, length: 0)])

        XCTAssertEqual(policy.visibility(for: span, in: source), .concealed)
    }

    func testRevealsEscapeMarkupWhenEditingItsLine() {
        let source = #"Use \*literal\* markers."#
        let span = MarkdownParser().parse(source).spans[0]
        let literalLocation = (source as NSString).range(of: "literal").location
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: literalLocation, length: 0)])

        XCTAssertEqual(policy.visibility(for: span, in: source), .revealed)
    }

    func testConcealsEscapeMarkupWhenEditingAnotherLine() {
        let source = #"Use \*literal\* markers."# + "\nPlain"
        let span = MarkdownParser().parse(source).spans[0]
        let plainLocation = (source as NSString).range(of: "Plain").location
        let policy = MarkupVisibilityPolicy(activeRanges: [NSRange(location: plainLocation, length: 0)])

        XCTAssertEqual(policy.visibility(for: span, in: source), .concealed)
    }
}
