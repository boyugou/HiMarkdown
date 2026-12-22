import WebKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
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

    /// Without these two lengths an inline formula stood above the line of text,
    /// and a long numbered formula lost both its ends.
    func testFormulasKeepTheirPlaceInTheLine() throws {
        let source = "A $x_j$ in text.\n\n$$\n\\style{position:fixed;vertical-align:9ex}{a} + b\n$$\n"
        let html = MarkdownExportMathPreRenderer.substitutingMath(
            in: MarkdownHTMLExporter.htmlDocument(from: source, title: nil), source: source, syntaxOptions: .default
        )
        let styles = html.matches(of: /<svg style="([^"]*)"/).map { String($0.1) }
        XCTAssertEqual(styles.count, 2)
        XCTAssertNotNil(try styles.first?.wholeMatch(of: Regex("vertical-align: -[0-9.]+ex")))
        XCTAssertTrue(styles.last?.contains("min-width: ") ?? false)
        XCTAssertFalse(html.contains("position:fixed;"))
        XCTAssertFalse(html.contains("9ex}") || styles.contains { $0.contains(" 9ex") })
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

    func testLinesInAFormulaAreVisibleInTheExport() async throws {
        let source = "$$\n\\begin{array}{|c:c|} \\hline a & b \\\\ \\hline \\end{array}\n$$"
        let html = render(source).replacingOccurrences(of: MarkdownHTMLExporter.mathJaxHead, with: "")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        webView.loadHTMLString(html, baseURL: nil)
        let script = """
        (() => {
            const styles = [...document.querySelectorAll('[data-line], [data-frame]')].map(line => getComputedStyle(line));
            return styles.length ? styles.map(style => style.strokeWidth + ' ' + style.strokeDasharray).join('|') : null;
        })()
        """
        var lines: [Substring] = []
        for _ in 0..<100 where lines.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
            lines = await (try? webView.evaluateJavaScript(script) as? String)?.split(separator: "|") ?? []
        }
        XCTAssertGreaterThanOrEqual(lines.count, 2)
        XCTAssertTrue(lines.allSatisfy { $0.hasPrefix("70px") }, "\(lines)")
        XCTAssertTrue(lines.contains { $0.contains("140") }, "\(lines)")
    }
}
