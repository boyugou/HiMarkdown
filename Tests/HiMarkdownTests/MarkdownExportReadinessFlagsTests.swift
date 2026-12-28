import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Exported HTML signals when MathJax has finished typesetting. The flag is set
/// together with the loader, and `__mathReady` on completion.
final class MarkdownExportReadinessFlagsTests: XCTestCase {
    func testMathDocumentInjectsReadinessFlag() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "Inline $x=1$ math.", title: "T")
        XCTAssertTrue(html.contains("__mathRequired"))
        XCTAssertTrue(html.contains("__mathReady"))
    }

    func testPlainDocumentInjectsNoFlag() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "Just prose.", title: "T")
        XCTAssertFalse(html.contains("__mathRequired"))
    }
}
