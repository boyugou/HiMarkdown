import PDFKit
import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownPDFExporterTests: XCTestCase {
    func testHTMLForExportContainsRenderedHeadingAndTitle() {
        let html = MarkdownPDFExporter.htmlForExport(from: "# Hello", title: "T")
        XCTAssertFalse(html.isEmpty)
        XCTAssertTrue(html.contains("<h1 id=\"hello\">Hello</h1>"), html)
        XCTAssertTrue(html.contains("<title>T</title>"), html)
    }

    func testHTMLForExportMatchesHTMLExporter() {
        let source = "## Sub\n\nA paragraph with **bold**."
        let title = "Doc"
        XCTAssertEqual(
            MarkdownPDFExporter.htmlForExport(from: source, title: title),
            MarkdownHTMLExporter.htmlDocument(from: source, title: title)
        )
    }

    func testHTMLForExportPassesSyntaxOptionsThrough() {
        let source = "==mark=="
        let html = MarkdownPDFExporter.htmlForExport(
            from: source,
            title: "Doc",
            syntaxOptions: MarkdownSyntaxOptions(highlight: false)
        )

        XCTAssertFalse(html.contains("<mark>"), html)
        XCTAssertTrue(html.contains("==mark=="), html)
    }

    func testWritePDFCreatesPaginatedSelectablePDFForLongDocument() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_WEBKIT_PDF_EXPORT_TEST"] == "1",
            "WKWebView PDF printing requires a windowed AppKit run loop; set RUN_WEBKIT_PDF_EXPORT_TEST=1 for local verification."
        )
        let packageRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let showcaseURL = packageRoot.appendingPathComponent("Samples/showcase.md")
        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: showcaseURL.path),
            "Samples/showcase.md is only available when tests run from the package root."
        )
        let source = try String(contentsOf: showcaseURL, encoding: .utf8)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("showcase-\(UUID().uuidString)")
            .appendingPathExtension("pdf")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        try await MarkdownPDFExporter.writePDF(from: source, title: "Showcase", to: outputURL)

        let document = try XCTUnwrap(PDFDocument(url: outputURL))
        let text = (0..<document.pageCount)
            .compactMap { document.page(at: $0)?.string }
            .joined(separator: "\n")
        print("showcase.md PDF pageCount: \(document.pageCount)")
        XCTAssertGreaterThan(document.pageCount, 1)
        XCTAssertTrue(text.contains("Hi Markdown"), text)
    }
}
