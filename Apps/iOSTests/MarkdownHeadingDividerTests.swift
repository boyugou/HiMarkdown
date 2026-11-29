import XCTest
import UIKit
import MarkdownCore
@testable import HiMarkdowniOS

/// The iOS editor draws a hairline rule under H1 and H2 headings (matching the
/// macOS editor) so a heading reads as a titled section divider. These pin the
/// geometry seam the draw pass uses: a rule for each H1/H2, none for deeper
/// headings or other blocks, spanning the text column just below the heading.
@MainActor
final class MarkdownHeadingDividerTests: XCTestCase {
    private func laidOutTextView(_ source: String) -> MarkdownTextView {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller.textView
    }

    func testDividersDrawnUnderH1AndH2Only() {
        let textView = laidOutTextView("# Title\n\nBody.\n\n## Section\n\nMore.\n\n### Sub\n\nText.\n")
        XCTAssertEqual(textView.headingDividerRects().count, 2,
                       "a rule under the H1 and the H2, but not the H3 or paragraphs")
    }

    func testNoDividersWithoutHeadings() {
        let textView = laidOutTextView("Just a paragraph.\n\nAnother paragraph.\n")
        XCTAssertTrue(textView.headingDividerRects().isEmpty, "prose-only content draws no heading rules")
    }

    func testDividerIsAThinColumnWidthRuleBelowTheHeading() throws {
        let textView = laidOutTextView("# Title\n\nBody paragraph.\n")
        let rule = try XCTUnwrap(textView.headingDividerRects().first)
        XCTAssertEqual(rule.height, 1, "the divider is a hairline")
        XCTAssertEqual(rule.minX, textView.textContainerInset.left, accuracy: 0.5, "it starts at the text column edge")
        XCTAssertGreaterThan(rule.width, 200, "it spans the text column")

        // The rule sits below the heading's text, in the gap before the body.
        let headingGlyphs = textView.layoutManager.glyphRange(
            forCharacterRange: NSRange(location: 0, length: 1), actualCharacterRange: nil
        )
        let headingRect = textView.layoutManager.boundingRect(forGlyphRange: headingGlyphs, in: textView.textContainer)
        XCTAssertGreaterThan(rule.minY, headingRect.maxY, "the rule hangs below the heading text")
    }
}
