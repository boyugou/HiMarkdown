import XCTest
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

/// An unclosed `$$` block parses to the end of the document; concealing it the
/// way a closed block conceals would hide everything below a stray `$$`. The
/// renderer keeps unclosed math blocks as visible source.
final class MarkdownUnclosedMathBlockRenderingTests: XCTestCase {
    private func font(at location: Int, in rendered: NSAttributedString) throws -> NSFont {
        try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
    }

    func testUnclosedMathBlockKeepsSourceAndFollowingProseVisible() throws {
        let source = "$$\nx+y\n\nprose paragraph continues here\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        XCTAssertEqual(rendered.string, source, "source fidelity")
        let fence = try font(at: 0, in: rendered)
        XCTAssertGreaterThan(fence.pointSize, 1, "the stray $$ fence stays visible")
        let body = try font(at: ns.range(of: "x+y").location, in: rendered)
        XCTAssertGreaterThan(body.pointSize, 1, "the math source stays visible")
        let prose = try font(at: ns.range(of: "prose").location, in: rendered)
        XCTAssertGreaterThan(prose.pointSize, 1, "text after the stray $$ stays visible")
    }

    func testClosedMathBlockStillConcealsWhenInactive() throws {
        let source = "$$\nx+y\n$$\nafter text\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let fence = try font(at: 0, in: rendered)
        XCTAssertLessThan(fence.pointSize, 1, "a closed block's fence conceals when the caret is outside")
        let after = try font(at: ns.range(of: "after").location, in: rendered)
        XCTAssertGreaterThan(after.pointSize, 1, "text after the closed block renders normally")
    }
}
