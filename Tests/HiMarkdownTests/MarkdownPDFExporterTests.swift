import PDFKit
import WebKit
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

    /// Paper has no room beside the page: the last columns and both ends of a
    /// long formula were cut off, and the rest of the text became smaller.
    func testWideContentBecomesNarrowerThanThePage() async throws {
        let word = "averyveryverylongword"
        func table(columns: Int) -> String {
            "|\(String(repeating: " \(word) |", count: columns))\n|\(String(repeating: " --- |", count: columns))\n"
        }
        let source = """
        Text.

        | A | B |
        | --- | --- |
        | Short | \(String(repeating: "A sentence that wraps. ", count: 20)) |

        \(table(columns: 4))
        > \(table(columns: 4).replacingOccurrences(of: "\n", with: "\n> "))

        \(table(columns: 30))
        $$
        \((1...40).map { "a_{\($0)}" }.joined(separator: " + "))
        $$

        https://example.com/\(String(repeating: "segment", count: 60))
        """
        let html = MarkdownExportMathPreRenderer.substitutingMath(
            in: MarkdownPDFExporter.htmlForExport(from: source, title: nil), source: source, syntaxOptions: .default
        )
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let loaded = expectation(description: "loaded")
        let loader = PageLoader { loaded.fulfill() }
        webView.navigationDelegate = loader
        webView.loadHTMLString(html, baseURL: nil)
        await fulfillment(of: [loaded], timeout: 20)

        await MarkdownPDFExporter.fitWideContent(in: webView, pageWidth: 480)
        webView.mediaType = "print"
        let measured = try await webView.callAsyncJavaScript("""
        document.body.style.width = '600px';
        const result = [document.documentElement.scrollWidth];
        for (const table of document.querySelectorAll('table')) {
          result.push(parseFloat(getComputedStyle(table).fontSize) / 16);
        }
        result.push(Number(document.querySelector('.math-block').style.zoom || 1));
        return result;
        """, arguments: [:], in: nil, contentWorld: .defaultClient) as? [Double]
        let result = try XCTUnwrap(measured)
        XCTAssertEqual(result.count, 6)
        XCTAssertLessThanOrEqual(result[0], 600, "nothing is wider than the page")
        XCTAssertEqual(result[1], 1, "a table that fits keeps its size")
        XCTAssertEqual(result[2], 0.6, accuracy: 0.1)
        XCTAssertLessThan(result[3], result[2], "a quote leaves less room")
        XCTAssertEqual(result[4], 0.35, accuracy: 0.16, "thirty columns")
        XCTAssertEqual(result[5], 0.3, accuracy: 0.05, "the formula")
    }

    func testPaperStaysLightWhileTheSystemIsDark() {
        let appearance = NSApplication.shared.appearance
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        defer { NSApplication.shared.appearance = appearance }
        overridePreference(EditorPreferences.exportMatchesEditorAppearanceKey, with: true)
        overridePreference(ThemeStore.selectedIDKey, with: EditorTheme.system.id.uuidString)
        for auto in [true, false] {
            overridePreference(ThemeStore.autoByAppearanceKey, with: auto)
            let paper = MarkdownExportThemeCSS.combinedCustomCSS(for: .paper)
            XCTAssertTrue(paper.contains("background: #FFFFFF;"))
            XCTAssertFalse(paper.contains("dark"))
            let picture = MarkdownExportThemeCSS.combinedCustomCSS(for: .picture)
            XCTAssertTrue(picture.contains("color-scheme: dark"), "a picture shows the editor as it is")
            XCTAssertFalse(picture.contains("background: #FFFFFF;"))
        }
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

private final class PageLoader: NSObject, WKNavigationDelegate {
    private let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onFinish()
    }
}
