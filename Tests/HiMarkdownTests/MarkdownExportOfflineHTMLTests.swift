import MarkdownCore
import WebKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport

/// PDF, PNG, and print load the export into a JavaScript-enabled WebView. After
/// math and diagrams are rendered to inline SVG offline, nothing may remain that
/// fetches or runs script from the network.
@MainActor
final class MarkdownExportOfflineHTMLTests: XCTestCase {
    func testPreparedMathDocumentCarriesNoRemoteScriptAndKeepsTheRenderedMath() async {
        let source = "Inline $x^2$ here.\n\n$$\\frac{a}{b}$$\n"
        let parsed = MarkdownParser().parse(source)
        let base = MarkdownHTMLExporter.htmlDocument(from: source, title: "Math", parsed: parsed)
        XCTAssertTrue(base.contains("cdn.jsdelivr.net"), "the browser-facing document keeps its fallback loader")

        let prepared = await MarkdownExportOfflineHTML.prepared(
            baseHTML: base, source: source, parsed: parsed, diagramLook: .paper
        )

        XCTAssertFalse(prepared.contains("cdn.jsdelivr.net"), "an export must not contact a CDN")
        XCTAssertFalse(prepared.contains("__mathRequired"), "no loader means no readiness flag to wait for")
        XCTAssertTrue(prepared.contains("<svg"), "the math is inlined as SVG")
    }

    func testRemovingRemoteLoaders() {
        let html = "<head>\(MarkdownHTMLExporter.mathJaxHead)</head><body></body>"

        let cleaned = MarkdownExportOfflineHTML.removingRemoteLoaders(from: html)

        XCTAssertEqual(cleaned, "<head></head><body></body>")
    }

    /// Every diagram brings a stylesheet of its own, and all of them are in one page.
    func testADiagramKeepsItsColorsBesideAnother() async throws {
        let source = ["#ff0000", "#00ff00"].map {
            "```mermaid\ngraph LR\nA[Node]:::mark\nclassDef mark fill:\($0)\n```"
        }.joined(separator: "\n\n")
        let parsed = MarkdownParser(syntaxOptions: .default).parse(source)
        let html = await MarkdownExportOfflineHTML.prepared(
            baseHTML: MarkdownHTMLExporter.htmlDocument(from: source, title: nil, parsed: parsed),
            source: source, parsed: parsed, diagramLook: .paper
        )
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 600, height: 600))
        page.loadHTMLString(html, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while page.isLoading, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let fills = try await page.evaluateJavaScript(
            "[...document.querySelectorAll('.mermaid-svg .node.mark > rect')].map(node => getComputedStyle(node).fill)"
        ) as? [String]
        XCTAssertEqual(fills, ["rgb(255, 0, 0)", "rgb(0, 255, 0)"])
    }
}
