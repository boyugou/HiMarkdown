import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A footnote definition's `[^1]:` label renders as readable dimmed source
/// (like ordered-list numbers): it is the only thing identifying which note a
/// stacked definition belongs to, so it must not conceal.
final class MarkdownFootnoteDefinitionRenderingTests: XCTestCase {
    func testFootnoteContinuationLineIsNotRenderedAsIndentedCode() {
        // A 4-space-indented continuation of a footnote definition parses as
        // indented code; it must be restyled as footnote body (no code panel).
        let source = "Body[^a].\n\n[^a]: First line of the note\n    continued body line\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contLoc = (source as NSString).range(of: "continued body").location
        XCTAssertNil(
            rendered.attribute(.hiMarkdownCodeBlock, at: contLoc, effectiveRange: nil),
            "a footnote continuation line must not carry a code-block panel"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testFootnoteDefinitionLabelStaysReadableWhenInactive() throws {
        let source = "Body[^1].\n\n[^1]: the note\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let labelLocation = (source as NSString).range(of: "[^1]:").location

        let font = try XCTUnwrap(
            rendered.attribute(.font, at: labelLocation, effectiveRange: nil) as? NSFont
        )
        XCTAssertGreaterThan(font.pointSize, 1, "the label keeps a readable size")
    }
}
