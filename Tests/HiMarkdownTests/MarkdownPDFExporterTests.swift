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

    func testWritePDFRepeatsColumnLabelsOnTableContinuationPages() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_WEBKIT_PDF_EXPORT_TEST"] == "1",
            "WKWebView PDF printing requires a windowed AppKit run loop."
        )
        let rows = (1...42).map { String(format: "STATION-%03d", $0) }
        let table = (["| Station name | Log entry | Count |", "| --- | --- | ---: |"] +
            rows.map { "| \($0) | A note that stays with this row. | 3 |" }).joined(separator: "\n")
        let source = "# Field log\n\nNotes before the table.\n\n\(table)\n\n## Next steps\n\nNotes after the table."
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        try await MarkdownPDFExporter.writePDF(from: source, title: "Field log", to: outputURL)

        let document = try XCTUnwrap(PDFDocument(url: outputURL))
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
        let tablePages = pages.filter { $0.contains("STATION-") }
        XCTAssertGreaterThan(tablePages.count, 1, "The fixture must span multiple pages.")
        for (index, page) in tablePages.enumerated() {
            let firstRow = try XCTUnwrap(page.range(of: "STATION-"))
            let beforeRows = page[..<firstRow.lowerBound]
            XCTAssertTrue(beforeRows.contains("Station name"), "Missing first column label on table page \(index + 1)")
            XCTAssertTrue(beforeRows.contains("Log entry"), "Missing second column label on table page \(index + 1)")
            XCTAssertTrue(beforeRows.contains("Count"), "Missing third column label on table page \(index + 1)")
        }
        let text = pages.joined(separator: "\n")
        for row in rows {
            XCTAssertEqual(text.components(separatedBy: row).count, 2, "Expected exactly one occurrence of \(row)")
        }
        XCTAssertTrue(text.contains("Notes before the table."))
        XCTAssertTrue(text.contains("Notes after the table."))
    }

}
