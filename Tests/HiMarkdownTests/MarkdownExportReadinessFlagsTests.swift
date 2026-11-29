import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// Exported HTML signals when MathJax / Mermaid have finished typesetting so
/// PNG and PDF exporters (which previously snapshotted before the async CDN
/// scripts could render) can wait for the real output. The flags are set
/// synchronously when the loader is injected and `__ready` is set on completion.
final class MarkdownExportReadinessFlagsTests: XCTestCase {
    func testMathDocumentInjectsReadinessFlag() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "Inline $x=1$ math.", title: "T")
        XCTAssertTrue(html.contains("__mathRequired"))
        XCTAssertTrue(html.contains("__mathReady"))
    }

    func testMermaidDocumentInjectsReadinessFlag() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "```mermaid\ngraph TD\nA-->B\n```\n", title: "T")
        XCTAssertTrue(html.contains("__mermaidRequired"))
        XCTAssertTrue(html.contains("__mermaidReady"))
    }

    func testPlainDocumentInjectsNeitherFlag() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "Just prose.", title: "T")
        XCTAssertFalse(html.contains("__mathRequired"))
        XCTAssertFalse(html.contains("__mermaidRequired"))
    }
}
