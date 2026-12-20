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

    /// Whole-document export fidelity: every major construct in the showcase must
    /// reach the exported HTML as its rendered equivalent, with no raw Markdown or
    /// LaTeX leaking through. Guards the shared export pipeline end to end.
    func testHTMLExportOfShowcaseRendersAllMajorFeatures() throws {
        let showcaseURL = try XCTUnwrap(
            Self.showcaseURL(),
            "Samples/showcase.md should be available from the repository root"
        )
        let source = try String(contentsOf: showcaseURL, encoding: .utf8)
        let url = try DocumentExport.htmlFileURL(source: source, title: "showcase", documentURL: showcaseURL)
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
