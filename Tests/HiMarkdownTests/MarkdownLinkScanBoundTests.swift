import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// A long line of unmatched `[` previously made link parsing O(n²) (each `[`
/// rescanned to end), so a ~20 KB line froze the parser for ~12 s — a freeze on
/// opening such a file. The link-text scan is now capped, keeping it linear.
final class MarkdownLinkScanBoundTests: XCTestCase {
    func testManyUnmatchedBracketsParseQuickly() {
        let input = String(repeating: "[", count: 20_000)
        let start = Date()
        _ = MarkdownHTMLExporter.htmlBody(from: input)
        let elapsed = -start.timeIntervalSinceNow
        XCTAssertLessThan(elapsed, 5.0, "link-text scan regressed to quadratic (\(elapsed)s)")
    }

    func testLegitimateLinksStillParse() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[text](https://example.com)"),
            #"<p><a href="https://example.com">text</a></p>"#
        )
        // Link text up to the cap still works.
        let longText = String(repeating: "a", count: 500)
        XCTAssertTrue(MarkdownHTMLExporter.htmlBody(from: "[\(longText)](u)").contains("<a href=\"u\">"))
    }

    func testLargeDataURLDestinationStillParses() {
        // Destinations are not capped tightly — a big base64 data image link works.
        let dataURL = "data:image/png;base64," + String(repeating: "A", count: 50_000)
        let html = MarkdownHTMLExporter.htmlBody(from: "![x](\(dataURL))")
        XCTAssertTrue(html.contains(dataURL), "large data-URL destination must survive")
    }

    func testManySiblingEmphasisSpansRenderQuickly() {
        // `a*a*a*…` produces thousands of sibling emphasis spans in one paragraph;
        // selecting top-level spans with a pairwise containment check was O(n²)
        // (~7 s for 40 KB). The render must stay near-linear.
        let input = String(repeating: "a*", count: 20_000)
        let start = Date()
        _ = MarkdownHTMLExporter.htmlBody(from: input)
        let elapsed = -start.timeIntervalSinceNow
        XCTAssertLessThan(elapsed, 2.0, "top-level span selection regressed to quadratic (\(elapsed)s)")
    }

    func testNestedEmphasisStillRendersCorrectly() {
        // Guards that the linear top-level sweep preserves nesting semantics.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**a *b* c**"),
            "<p><strong>a <em>b</em> c</strong></p>"
        )
    }
}
