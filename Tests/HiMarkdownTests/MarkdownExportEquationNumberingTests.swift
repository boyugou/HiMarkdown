import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// Exported display math must carry the same sequential equation numbers the
/// editor draws next to each `$$…$$` block, and inline `\ref`/`\eqref` must
/// resolve to those numbers — so an exported document matches what the editor
/// shows. Math fenced code (```math) is not a `.mathBlock` and stays unnumbered,
/// matching the editor.
final class MarkdownExportEquationNumberingTests: XCTestCase {
    func testDisplayMathBlocksAreNumberedSequentially() {
        let source = "$$\na=b\n$$\n\nSome prose.\n\n$$\nc=d\n$$"
        let html = MarkdownHTMLExporter.htmlBody(from: source)

        XCTAssertTrue(html.contains(#"\tag{1}"#), "first equation must be tagged (1)")
        XCTAssertTrue(html.contains(#"\tag{2}"#), "second equation must be tagged (2)")
        let firstTag = try? XCTUnwrap(html.range(of: #"\tag{1}"#))
        let secondTag = try? XCTUnwrap(html.range(of: #"\tag{2}"#))
        if let firstTag, let secondTag {
            XCTAssertTrue(firstTag.lowerBound < secondTag.lowerBound, "equations numbered in document order")
        }
    }

    func testMathFenceIsNotNumbered() {
        let source = "```math\na=b\n```"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertFalse(html.contains(#"\tag{"#), "a ```math fence is not a display equation and must stay unnumbered")
    }

    func testLabelStrippedFromExportedBody() {
        let source = "$$\n\\label{eq:x} a=b\n$$"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertFalse(html.contains(#"\label"#), "\\label is resolved out of band and stripped from the exported body")
        XCTAssertTrue(html.contains(#"\tag{1}"#))
    }

    func testInlineRefAndEqrefResolveToEquationNumber() {
        let source = "$$\n\\label{eq:e} E=mc^2\n$$\n\nSee $\\eqref{eq:e}$ and $\\ref{eq:e}$."
        let html = MarkdownHTMLExporter.htmlBody(from: source)

        XCTAssertFalse(html.contains("eqref"), "\\eqref must be resolved, not emitted literally")
        XCTAssertFalse(html.contains(#"\ref{"#), "\\ref must be resolved, not emitted literally")
        XCTAssertTrue(html.contains("(1)"), "\\eqref{eq:e} resolves to (1)")
        XCTAssertEqual(
            html.components(separatedBy: "math-ref").count - 1, 2,
            "both \\eqref and \\ref render as resolved reference spans"
        )
    }

    func testEnvironmentBodyIsNotTagged() {
        // An align environment numbers its own lines; appending \tag outside it
        // would be invalid, so the exporter leaves environment bodies untagged.
        let source = "$$\n\\begin{align} a &= b \\end{align}\n$$"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertFalse(html.contains(#"\tag{"#), "environment bodies must not get an outer \\tag")
    }
}
