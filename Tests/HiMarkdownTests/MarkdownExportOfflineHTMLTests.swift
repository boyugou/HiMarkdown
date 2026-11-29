import XCTest
import MarkdownCore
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

        let prepared = await MarkdownExportOfflineHTML.prepared(baseHTML: base, source: source, parsed: parsed)

        XCTAssertFalse(prepared.contains("cdn.jsdelivr.net"), "an export must not contact a CDN")
        XCTAssertFalse(prepared.contains("__mathRequired"), "no loader means no readiness flag to wait for")
        XCTAssertTrue(prepared.contains("<svg"), "the math is inlined as SVG")
    }

    func testRemovingRemoteLoadersDropsBothLoaders() {
        let html = "<head>\(MarkdownHTMLExporter.mathJaxHead)\(MarkdownHTMLExporter.mermaidHead)</head><body></body>"

        let cleaned = MarkdownExportOfflineHTML.removingRemoteLoaders(from: html)

        XCTAssertEqual(cleaned, "<head></head><body></body>")
    }
}
