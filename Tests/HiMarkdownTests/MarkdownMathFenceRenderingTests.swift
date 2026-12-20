import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A fenced code block tagged `math` (the fenced-math convention) renders as a
/// display-math equation in the editor, not as a source code block.
final class MarkdownMathFenceRenderingTests: XCTestCase {
    private func attribute(_ key: NSAttributedString.Key, anywhereIn rendered: NSAttributedString) -> Bool {
        var found = false
        rendered.enumerateAttribute(key, in: NSRange(location: 0, length: rendered.length)) { value, _, stop in
            if value != nil { found = true; stop.pointee = true }
        }
        return found
    }

    func testMathTaggedFenceRendersAsDisplayMathNotCode() {
        // A matrix uses the native grid layout (no MathJax run loop needed), so the
        // equation image renders in a headless test.
        let source = "```math\n\\begin{pmatrix} a & b \\\\ c & d \\end{pmatrix}\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)

        XCTAssertTrue(
            attribute(.hiMarkdownBlockImageGlyph, anywhereIn: rendered),
            "a ```math fence should install a display-math image glyph"
        )
        XCTAssertFalse(
            attribute(.hiMarkdownCodeBlock, anywhereIn: rendered),
            "a rendered ```math fence must not draw a code panel"
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testOrdinaryFenceStillRendersAsCode() {
        // Guard the routing: a non-math/mermaid language stays a code panel.
        let source = "```swift\nlet x = 1\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        XCTAssertTrue(
            attribute(.hiMarkdownCodeBlock, anywhereIn: rendered),
            "an ordinary fenced code block keeps its code panel"
        )
        XCTAssertFalse(
            attribute(.hiMarkdownBlockImageGlyph, anywhereIn: rendered),
            "an ordinary code block installs no block image"
        )
    }
}
