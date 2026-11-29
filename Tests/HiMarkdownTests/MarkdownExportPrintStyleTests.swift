import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// PDF and Print both render the exported HTML document in WebKit (paginated),
/// so the stylesheet carries `@media print` rules that keep block constructs
/// from splitting across pages and force paper-light colors. PNG export renders
/// a single screen-media image and is unaffected.
final class MarkdownExportPrintStyleTests: XCTestCase {
    private var document: String {
        MarkdownHTMLExporter.htmlDocument(from: "# Title\n\nbody", title: "T")
    }

    func testEmitsPrintMediaBlock() {
        XCTAssertTrue(document.contains("@media print"))
    }

    func testAvoidsBreakingBlockConstructsInsidePages() {
        let css = document
        XCTAssertTrue(css.contains("page-break-inside: avoid"))
        // Code, tables, blockquotes, and images must not split across pages.
        for selector in ["pre", "table", "blockquote", "img"] {
            XCTAssertTrue(css.contains(selector), "print rule should cover \(selector)")
        }
        // The pre-rendered diagram class (what PDF/print actually emit, not the
        // CDN-fallback `pre.mermaid`) must also avoid splitting across pages.
        XCTAssertTrue(css.contains(".mermaid-svg"), "print rule should cover pre-rendered Mermaid diagrams")
    }

    func testKeepsHeadingsWithFollowingContent() {
        XCTAssertTrue(document.contains("page-break-after: avoid"))
    }

    func testSetsPaperPageMargin() {
        // Without `@page { margin: … }`, WKWebView's PDF runs content edge-to-edge.
        XCTAssertTrue(document.contains("@page"))
        XCTAssertTrue(document.contains("margin: 0.75in"))
    }
}
