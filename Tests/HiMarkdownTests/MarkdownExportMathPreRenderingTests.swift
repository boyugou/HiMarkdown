import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// PNG/PDF export pre-renders math through the offline `MathJaxSVGRenderer`
/// (JSCore) so a math document doesn't depend on the CDN MathJax script loading
/// or async-typesetting before the snapshot.
@MainActor
final class MarkdownExportMathPreRenderingTests: XCTestCase {
    private func render(_ source: String) -> String {
        let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "T")
        return MarkdownExportMathPreRenderer.substitutingMath(in: html, source: source, syntaxOptions: .default)
    }

    func testInlineMathBecomesInlineSVG() {
        let out = render(#"See $x = 1$ here."#)
        XCTAssertTrue(out.contains("<svg"), "inline math should become inline SVG")
        XCTAssertFalse(out.contains(#"\(x = 1\)"#), "raw \\(…\\) should be gone")
    }

    func testBlockMathBecomesInlineSVG() {
        let out = render("$$\nx = 1\n$$\n")
        XCTAssertTrue(out.contains("<svg"))
        XCTAssertFalse(out.contains(#"\[x = 1\]"#))
    }

    func testFencedMathBlockBecomesInlineSVG() {
        // A ```math fence emits the same math-block div as $$, so it must
        // pre-render to SVG offline too (not fall back to the CDN loader).
        let out = render("```math\nx = 1\n```\n")
        XCTAssertTrue(out.contains("<svg"), "```math fence should become inline SVG")
        XCTAssertFalse(out.contains(#"\[x = 1\]"#), "raw \\[…\\] should be gone")
    }

    func testDocumentWithoutMathIsUnchanged() {
        let source = "Just prose, no math."
        let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "T")
        let out = MarkdownExportMathPreRenderer.substitutingMath(in: html, source: source, syntaxOptions: .default)
        XCTAssertEqual(out, html)
    }

    // MARK: - Inline SVG is sanitized at the splice site (invariant #3)

    func testInlineSVGSanitizerClampsDangerousHrefs() {
        let svg = #"<svg><a xlink:href="javascript:alert(1)"><text>x</text></a><a href="data:text/html,<script>1</script>"><text>y</text></a></svg>"#
        let clean = sanitizeInlineSVG(svg)
        XCTAssertFalse(clean.contains("javascript:"), "javascript: href must be clamped")
        XCTAssertFalse(clean.contains("data:text/html"), "non-image data: href must be clamped")
        XCTAssertTrue(clean.contains(##"xlink:href="#"##), "xlink: prefix is preserved while the URL is clamped")
    }

    func testInlineSVGSanitizerStripsHandlersStyleAndScript() {
        let svg = #"<svg onload="steal()" style="position:fixed"><script>evil()</script><foreignObject><body onclick="x">hi</body></foreignObject><rect/></svg>"#
        let clean = sanitizeInlineSVG(svg)
        XCTAssertFalse(clean.localizedCaseInsensitiveContains("onload"), "event handlers stripped")
        XCTAssertFalse(clean.localizedCaseInsensitiveContains("onclick"), "nested event handlers stripped")
        XCTAssertFalse(clean.localizedCaseInsensitiveContains("style="), "style attributes stripped")
        XCTAssertFalse(clean.localizedCaseInsensitiveContains("<script"), "script element removed")
        XCTAssertFalse(clean.localizedCaseInsensitiveContains("<foreignobject"), "foreignObject removed")
        XCTAssertTrue(clean.contains("<rect/>"), "benign SVG content survives")
    }

    func testAdversarialHrefLatexNeverInlinesJavascript() {
        // The real attack vector: `\href` in user LaTeX renders to an SVG `<a>`
        // whose href MathJax copies verbatim. The emit-site sanitizer must clamp
        // it before the SVG reaches the export WebView.
        let out = render(#"Click $\href{javascript:alert(1)}{x}$ now."#)
        XCTAssertFalse(out.contains("javascript:"), "no javascript: URL may survive into export HTML")
    }
}
