import MarkdownCore
import UIKit
import XCTest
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
        XCTAssertEqual(
            textView.headingDividerRects().count,
            2,
            "a rule under the H1 and the H2, but not the H3 or paragraphs"
        )
    }

    func testNoDividersWithoutHeadings() {
        let textView = laidOutTextView("Just a paragraph.\n\nAnother paragraph.\n")
        XCTAssertTrue(textView.headingDividerRects().isEmpty, "prose-only content draws no heading rules")
    }

    func testUnfinishedHeadingsKeepTheirMarkersInTheReadingView() throws {
        let source = "#\n\n##  \n\n> > #  \n\n## Title"
        let view = laidOutTextView(source)
        XCTAssertEqual(view.headingDividerRects().count, 1)
        for hash in [0, 3, (source as NSString).range(of: "> > #").location + 4] {
            let color = try XCTUnwrap(view.textStorage.attribute(
                .foregroundColor,
                at: hash,
                effectiveRange: nil
            ) as? UIColor)
            XCTAssertGreaterThan(color.cgColor.alpha, 0.5, "the literal marker remains visible at offset \(hash)")
        }
    }

    func testNativeDeletionImmediatelyRemovesTheDividerFromAnEmptyTitle() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        window.windowScene = scene
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(view)
        view.frame = window.bounds
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.source = "# T"
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: 3, length: 0)
        controller.applyRendering(preservingSelection: true)
        XCTAssertEqual(view.headingDividerRects().count, 1)

        view.deleteBackward()

        XCTAssertEqual(controller.source, "# ")
        XCTAssertEqual(view.selectedRange, NSRange(location: 2, length: 0))
        XCTAssertTrue(view.headingDividerRects().isEmpty)
        let color = try XCTUnwrap(view.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
        XCTAssertGreaterThan(color.cgColor.alpha, 0.5)
        XCTAssertGreaterThan(view.caretRect(for: view.endOfDocument).height, 8)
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
