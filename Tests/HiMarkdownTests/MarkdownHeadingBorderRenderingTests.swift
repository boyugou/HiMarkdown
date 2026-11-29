import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownHeadingBorderRenderingTests: XCTestCase {
    private func paragraphSpacing(at location: Int, in rendered: NSAttributedString) -> CGFloat {
        let style = rendered.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
        return style?.paragraphSpacing ?? 0
    }

    func testH1HasLargerParagraphSpacingThanParagraph() {
        let source = "# Title\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)

        let bodyLocation = (source as NSString).range(of: "Body").location
        XCTAssertGreaterThan(paragraphSpacing(at: 0, in: rendered), paragraphSpacing(at: bodyLocation, in: rendered))
    }

    func testH2HasLargerParagraphSpacingThanParagraphButSmallerThanH1() {
        let h1Source = "# Title\n\nBody"
        let h2Source = "## Title\n\nBody"
        let renderer = MarkdownAttributeRenderer()
        let h1Rendered = renderer.render(h1Source, width: 800)
        let h2Rendered = renderer.render(h2Source, width: 800)

        let h1Spacing = paragraphSpacing(at: 0, in: h1Rendered)
        let h2Spacing = paragraphSpacing(at: 0, in: h2Rendered)
        let bodyLocation = (h2Source as NSString).range(of: "Body").location
        let bodySpacing = paragraphSpacing(at: bodyLocation, in: h2Rendered)

        XCTAssertGreaterThan(h2Spacing, bodySpacing)
        XCTAssertLessThan(h2Spacing, h1Spacing)
    }

    func testH3ThroughH6FitInTheTaperingHierarchy() {
        // H3-H6 sit below H1/H2's larger top/bottom spacing but above the
        // body's compact spacing, in a smoothly tapering hierarchy (so a deep
        // outline still reads visually grouped without collapsing onto
        // adjacent paragraphs).
        let renderer = MarkdownAttributeRenderer()
        let h1Source = "# Title\n\nBody"
        let h1Rendered = renderer.render(h1Source, width: 800)
        let h1Spacing = paragraphSpacing(at: 0, in: h1Rendered)

        var previous = h1Spacing
        for hashes in ["###", "####", "#####", "######"] {
            let source = "\(hashes) Title\n\nBody"
            let rendered = renderer.render(source, width: 800)
            let headingSpacing = paragraphSpacing(at: 0, in: rendered)

            XCTAssertLessThan(headingSpacing, h1Spacing, "\(hashes) should not match H1 spacing")
            XCTAssertLessThanOrEqual(headingSpacing, previous, "\(hashes) should taper, not exceed the previous level")
            previous = headingSpacing
        }
    }

    func testH1ForegroundColorStaysLabelColor() {
        let source = "# Title\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        // The "T" of "Title" sits after "# " (location 2).
        let titleLocation = (source as NSString).range(of: "Title").location
        let color = rendered.attribute(.foregroundColor, at: titleLocation, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.labelColor)
    }

    func testRenderedStringEqualsSource() {
        let source = "# H1\n\n## H2\n\nBody"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        XCTAssertEqual(rendered.string, source)
    }
}
