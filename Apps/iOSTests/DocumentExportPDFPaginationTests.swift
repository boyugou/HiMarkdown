import PDFKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class DocumentExportPDFPaginationTests: XCTestCase {
    func testPDFExportPaginatesShowcaseMarkdown() async throws {
        let showcaseURL = try XCTUnwrap(
            Self.showcaseURL(),
            "Samples/showcase.md should be available from the repository root"
        )
        let source = try String(contentsOf: showcaseURL, encoding: .utf8)

        let url = try await DocumentExport.pdfFileURL(source: source, title: "showcase", documentURL: showcaseURL)
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: Array("%PDF".utf8)), "a PDF header, got \(data.prefix(8))")

        let document = try XCTUnwrap(PDFDocument(url: url))
        print("iOS showcase.md PDF pageCount: \(document.pageCount)")
        XCTAssertGreaterThan(document.pageCount, 1)
    }

    /// A table longer than a page must not take the rest of the document with it.
    func testPDFExportKeepsEverythingAfterAMultipageTable() async throws {
        for rows in [20, 45, 68, 140] {
            let table = (1...rows).map { "| Point \($0) | Rock pool survey | \($0) |" }.joined(separator: "\n")
            let source = """
            # Shore survey

            A short introduction.

            ## Observations

            | Survey point | Habitat | Count |
            | --- | --- | ---: |
            \(table)

            ## Transfer command

            ```sh
            rsync -a survey/ archive/
            ```

            End of field report.
            """
            let url = try await DocumentExport.pdfFileURL(source: source, title: "survey", documentURL: nil)
            defer { try? FileManager.default.removeItem(at: url) }
            let document = try XCTUnwrap(PDFDocument(url: url))
            let text = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
            for phrase in [
                "Observations",
                "Point 1 ",
                "Point \(rows) ",
                "Transfer command",
                "rsync",
                "End of field report."
            ] {
                XCTAssertTrue(text.contains(phrase), "\(rows) rows, \(document.pageCount) pages: missing \(phrase)")
            }
            let last = try XCTUnwrap(document.page(at: document.pageCount - 1)?.string)
            XCTAssertFalse(
                last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(rows) rows end in a blank page"
            )
        }
    }

    /// Paper has no room beside the page: the last columns were cut off.
    func testPDFExportKeepsWideContentOnThePage() async throws {
        let word = "averyveryverylongword"
        let source = """
        Text at its usual size.

        | One | Two | Three | Four | Five |
        | --- | --- | --- | --- | --- |
        | \(word) | \(word) | \(word) | \(word) | lastcolumn |

        |\(String(repeating: " \(word) |", count: 14)) Z9 |
        |\(String(repeating: " --- |", count: 15))
        |\(String(repeating: " \(word) |", count: 14)) Q7 |

        https://example.com/\(String(repeating: "segment", count: 30))addressend
        """
        let url = try await DocumentExport.pdfFileURL(source: source, title: "wide", documentURL: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let document = try XCTUnwrap(PDFDocument(url: url))
        let page = try XCTUnwrap(document.page(at: 0))
        func bounds(_ text: String) throws -> CGRect {
            try XCTUnwrap(document.findString(text, withOptions: []).first, text).bounds(for: page)
        }
        let column = try bounds("lastcolumn")
        XCTAssertLessThanOrEqual(column.maxX, 612 - 43)
        XCTAssertGreaterThan(column.maxX, 612 - 43 - 30, "the table is as wide as the page")
        XCTAssertLessThan(try column.height, try bounds("usual size").height * 0.9)
        XCTAssertLessThanOrEqual(try bounds("addressend").maxX, 612 - 43 + 1)
        let cells = (document.string ?? "").filter { "Z9Q7".contains($0) }
        XCTAssertEqual(cells.count, 4, "a table of many columns also breaks inside its words")
    }

    func testExportDrawsDiagramsTheEditorHasNotShown() async throws {
        let source = "```mermaid\nflowchart LR\n  A[Never \(UUID().uuidString.prefix(6))] --> B[Shown]\n```\n"
        let url = try await DocumentExport.htmlFileURL(source: source, title: "diagram", documentURL: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(html.contains("<div class=\"mermaid-svg\"><svg "))
        XCTAssertTrue(html.contains(">Shown<"))
        XCTAssertFalse(html.contains("flowchart LR"))
        XCTAssertFalse(html.contains("<script"), "the page needs no script")
    }

    /// Whole-document export fidelity: every major construct in the showcase must
    /// reach the exported HTML as its rendered equivalent, with no raw Markdown or
    /// LaTeX leaking through. Guards the shared export pipeline end to end.
    func testHTMLExportOfShowcaseRendersAllMajorFeatures() async throws {
        let showcaseURL = try XCTUnwrap(
            Self.showcaseURL(),
            "Samples/showcase.md should be available from the repository root"
        )
        let source = try String(contentsOf: showcaseURL, encoding: .utf8)
        let url = try await DocumentExport.htmlFileURL(source: source, title: "showcase", documentURL: showcaseURL)
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)

        for fragment in [
            "<h1",            // headings
            "<h2",
            "<svg",           // inline + block math pre-rendered to SVG
            "<table",         // pipe tables
            "<pre",           // fenced code blocks
            "<ul",            // unordered / task lists
            "<ol",            // ordered lists
            "<blockquote",    // blockquotes
            "<strong>",       // bold
            "<em>",           // italic
            "<a ",            // links
            "alert-note", "alert-tip", "alert-important", "alert-warning", "alert-caution"
        ] {
            XCTAssertTrue(html.contains(fragment), "showcase export HTML should contain \(fragment)")
        }
        for leak in ["[!NOTE]", "[!WARNING]", "\\frac", "\\begin{pmatrix}"] {
            XCTAssertFalse(html.contains(leak), "raw markup \(leak) must not leak into the export")
        }
    }

    private static func showcaseURL(filePath: String = #filePath) -> URL? {
        let testFileURL = URL(fileURLWithPath: filePath)
        let repositoryRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let candidates = [
            repositoryRoot.appendingPathComponent("Samples/showcase.md"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Samples/showcase.md")
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
