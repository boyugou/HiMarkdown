import XCTest
import MarkdownExport

/// The Quick Look preview reuses the HTML export pipeline to produce a
/// self-contained page. Math pre-rendering runs in JavaScriptCore, which is
/// headless-safe, so the composed output is asserted directly. Main-actor
/// confined because the math pre-renderer owns a non-thread-safe `JSContext`.
@MainActor
final class QuickLookPreviewHTMLTests: XCTestCase {
    private func html(_ source: String) -> String {
        QuickLookPreviewHTML.selfContainedHTML(source: source, title: "Doc", fileURL: nil)
    }

    func testRendersHeadingAndTable() {
        let out = html("# Title\n\n| a | b |\n| - | - |\n| 1 | 2 |\n")
        XCTAssertTrue(out.contains("<h1"), "heading should render")
        XCTAssertTrue(out.contains("<table"), "table should render")
        XCTAssertTrue(out.contains("<!DOCTYPE html>"), "self-contained document")
    }

    func testInlineMathBecomesInlineSVGAndCDNLoaderStripped() {
        let out = html("Energy is $E = mc^2$ today.\n")
        XCTAssertTrue(out.contains("<svg"), "math should pre-render to inline SVG")
        XCTAssertFalse(out.contains(#"\(E = mc^2\)"#), "raw inline math should be gone")
        // With every expression inlined, the CDN MathJax loader is stripped so
        // the preview references no network resources.
        XCTAssertFalse(out.contains("cdn.jsdelivr.net"), "CDN loader should be stripped")
        XCTAssertFalse(out.contains("__mathRequired"), "MathJax head should be stripped")
    }

    func testBlockMathBecomesSVG() {
        let out = html("$$\n\\frac{a}{b}\n$$\n")
        XCTAssertTrue(out.contains("<svg"))
        XCTAssertFalse(out.contains("\\frac"), "raw LaTeX should not leak")
    }

    func testMermaidCDNLoaderStrippedAndSourceKeptAsText() {
        let out = html("```mermaid\ngraph TD; A-->B;\n```\n")
        // Mermaid is not pre-rendered in the extension; its CDN loader must be
        // dropped (no network), leaving the diagram source as styled text.
        XCTAssertFalse(out.contains("mermaid@"), "mermaid CDN loader should be stripped")
        XCTAssertTrue(out.contains("class=\"mermaid\""), "diagram source kept as styled preformatted text")
    }

    func testUnresolvableLocalImageKeepsSourceWithoutCrashing() {
        let out = html("![alt](does-not-exist.png)\n")
        XCTAssertTrue(out.contains("<img"))
        // An unreadable local image keeps its original src (best-effort inlining).
        XCTAssertTrue(out.contains("does-not-exist.png"))
    }

    func testPlainDocumentHasNoNetworkReferences() {
        let out = html("# Hi\n\nA paragraph with **bold** text.\n")
        XCTAssertFalse(out.contains("http://"))
        XCTAssertFalse(out.contains("https://"))
    }
}
