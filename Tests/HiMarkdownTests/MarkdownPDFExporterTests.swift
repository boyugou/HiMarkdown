import PDFKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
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
            rows.map { name in
                let note = name == rows.last
                    ? "[Station detail](https://example.invalid/station/42)"
                    : "A note that stays with this row."
                return "| \(name) | \(note) | 3 |"
            }).joined(separator: "\n")
        let source = "# Field log\n\nNotes before the table.\n\n\(table)\n\n## Next steps\n\nNotes after the table."
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        try await MarkdownPDFExporter.writePDF(from: source, title: "Field log", to: outputURL)

        let document = try XCTUnwrap(PDFDocument(url: outputURL))
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
        try assertRepeatedHeaders(["Station name", "Log entry", "Count"], for: rows, in: document)
        let links = (0..<document.pageCount)
            .compactMap { document.page(at: $0) }
            .flatMap(\.annotations)
            .compactMap(\.url)
        XCTAssertTrue(links.contains { $0.absoluteString == "https://example.invalid/station/42" })
        XCTAssertFalse(links.contains { $0.host == "himarkdown.invalid" }, "Print measurements leaked into the PDF")
        let text = pages.joined(separator: "\n")
        for row in rows {
            XCTAssertEqual(text.components(separatedBy: row).count, 2, "Expected exactly one occurrence of \(row)")
        }
        XCTAssertTrue(text.contains("Notes before the table."))
        XCTAssertTrue(text.contains("Notes after the table."))
    }

    func testWritePDFKeepsSuccessiveTablesWithWrappedRowsAndSurroundingProse() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_WEBKIT_PDF_EXPORT_TEST"] == "1",
            "WKWebView PDF printing requires a windowed AppKit run loop."
        )
        let morning = (1...34).map { String(format: "AM%03d", $0) }
        let evening = (1...39).map { String(format: "PM%03d", $0) }
        let morningLabels = ["Morning", "Observation", "Depth"]
        let eveningLabels = ["Evening", "Condition", "Samples"]
        func table(_ rows: [String], labels: [String]) -> String {
            let contents = rows.enumerated().map { index, name in
                let detail = String(repeating: "Rising water covered the lower tide pools. ", count: index % 4 + 1)
                return "| \(name) | \(detail.trimmingCharacters(in: .whitespaces)) | 6 |"
            }
            return (["| \(labels.joined(separator: " | ")) |", "| --- | --- | ---: |"] + contents)
                .joined(separator: "\n")
        }
        let source = """
        # Tide chart

        \(String(repeating: "Before the first survey, we checked the tide chart and marked the trail. ", count: 36))

        \(table(morning, labels: morningLabels))

        ## Wait for the tide

        Work paused at noon to charge the camera.

        \(table(evening, labels: eveningLabels))

        | Short reference | Status |
        | --- | --- |
        | Key | Returned |

        End of the field notes.
        """
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: output) }

        try await MarkdownPDFExporter.writePDF(from: source, title: "Tide chart", to: output)

        let document = try XCTUnwrap(PDFDocument(url: output))
        try assertRepeatedHeaders(morningLabels, for: morning, in: document)
        try assertRepeatedHeaders(eveningLabels, for: evening, in: document)
        let text = try XCTUnwrap(document.string)
        XCTAssertEqual(text.components(separatedBy: "Short reference").count, 2)
        XCTAssertTrue(text.contains("Work paused at noon to charge the camera."))
        XCTAssertTrue(text.contains("End of the field notes."))
        for row in morning + evening {
            XCTAssertEqual(text.components(separatedBy: row).count, 2, "Expected exactly one occurrence of \(row)")
        }
    }

    private func assertRepeatedHeaders(
        _ labels: [String], for rows: [String], in document: PDFDocument
    ) throws {
        let tablePages = (0..<document.pageCount)
            .compactMap { document.page(at: $0) }
            .filter { $0.string?.contains(rows[0].dropLast(3)) == true }
        XCTAssertGreaterThan(tablePages.count, 1, "The fixture must span multiple pages.")
        var columnPositions: [String: CGFloat] = [:]
        for page in tablePages {
            let pageText = try XCTUnwrap(page.string)
            let firstRow = try XCTUnwrap(rows.first(where: { pageText.contains($0) }))
            let firstRowBounds = try XCTUnwrap(document.findString(firstRow, withOptions: .literal).first)
                .bounds(for: page)
            // PDFKit may read one column at a time. Use page coordinates to
            // verify all the labels are physically above the first body row.
            for label in labels {
                let matches = document.findString(label, withOptions: .literal).filter { $0.pages.contains(page) }
                XCTAssertEqual(matches.count, 1, "Expected one \(label) on page \(page.label ?? "?")")
                let bounds = try XCTUnwrap(matches.first).bounds(for: page)
                XCTAssertGreaterThan(bounds.midY, firstRowBounds.midY, "The label belongs above the data")
                if let firstX = columnPositions[label] {
                    XCTAssertEqual(bounds.minX, firstX, accuracy: 1, "A continuation shifted the \(label) column")
                } else {
                    columnPositions[label] = bounds.minX
                }
            }
        }
    }
}
