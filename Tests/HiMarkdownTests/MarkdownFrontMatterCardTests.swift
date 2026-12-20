import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The front-matter card insets its key/value lines from the card edges (so a
/// long `description:` wraps inside the card instead of running off the right
/// border) and conceals the `---` delimiter lines (the card already signals
/// "metadata"). Source fidelity preserved.
final class MarkdownFrontMatterCardTests: XCTestCase {
    private let source = """
    ---
    title: Hi Markdown
    description: A living tour of everything Hi Markdown renders, plus deep nesting for debug and review.
    ---

    Body.
    """

    func testKeyValueLinesAreInsetFromCardEdges() throws {
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let descLoc = (source as NSString).range(of: "description").location
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: descLoc,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertGreaterThan(para.headIndent, 0, "metadata text should be inset from the card's left edge")
        XCTAssertEqual(para.firstLineHeadIndent, para.headIndent, accuracy: 0.5)
        XCTAssertLessThan(para.tailIndent, 0, "metadata text should wrap inside the card, not run to the panel border")
    }

    func testDelimiterLinesAreConcealed() {
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let ns = source as NSString
        for fence in [ns.range(of: "---"), ns.range(of: "---", options: .backwards)] {
            let color = rendered.attribute(.foregroundColor, at: fence.location, effectiveRange: nil) as? NSColor
            let font = rendered.attribute(.font, at: fence.location, effectiveRange: nil) as? NSFont
            XCTAssertTrue(
                (color?.alphaComponent ?? 1) == 0 || (font?.pointSize ?? 99) < 1,
                "the `---` delimiter should be concealed"
            )
        }
    }

    func testCardHasMetadataPanelBackground() {
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let titleLoc = (source as NSString).range(of: "title").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCodeBlock, at: titleLoc, effectiveRange: nil) as? MarkdownCodeBlockBackground,
            "the front matter should render on a metadata card panel"
        )
    }

    func testSourceFidelityPreserved() {
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        XCTAssertEqual(rendered.string, source)
    }
}
