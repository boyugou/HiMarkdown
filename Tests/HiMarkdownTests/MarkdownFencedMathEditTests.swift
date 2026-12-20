import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A `math`-tagged fenced block (the fenced display-math convention) is
/// editable like `$$` math and Mermaid: caret outside freezes the equation image;
/// caret inside reveals the editable LaTeX source and a live preview below it.
final class MarkdownFencedMathEditTests: XCTestCase {
    private let source = "```math\n\\nabla \\cdot \\vec{E} = \\frac{\\rho}{\\varepsilon_0}\n```\n\nNext.\n"

    func testCaretOutsideFreezesTheEquation() {
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let body = (source as NSString).range(of: "\\nabla").location
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownBlockImageGlyph, at: body, effectiveRange: nil),
            "with the caret away, a math fence freezes to an equation image"
        )
    }

    func testCaretInsideRevealsSourceAndPreview() throws {
        let ns = source as NSString
        let caret = ns.range(of: "\\nabla").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )

        // Source is editable, not frozen into an image.
        XCTAssertNil(
            rendered.attribute(.hiMarkdownBlockImageGlyph, at: caret, effectiveRange: nil),
            "editing a math fence reveals the LaTeX source instead of the frozen image"
        )

        // A preview glyph is installed below, on the closing fence, with a reserved gap.
        let closing = ns.range(of: "```", options: .backwards)
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownMathPreview, at: closing.location, effectiveRange: nil),
            "editing a math fence shows the rendered equation as a preview below the source"
        )
        let para = try XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: closing.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        XCTAssertGreaterThan(para.paragraphSpacing, 30, "the preview reserves its height below the closing fence")
    }
}
