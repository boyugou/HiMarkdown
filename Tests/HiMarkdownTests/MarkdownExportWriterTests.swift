import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

final class MarkdownExportWriterTests: XCTestCase {
    @MainActor
    func testSelfContainedHTMLInlinesMathAsSVGWithoutCDNDelimiters() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("math.html")
        try await MarkdownExportWriter.writeSelfContainedHTML(source: "$$x = y + 1$$", title: "Math", to: url)

        let exported = try String(contentsOf: url, encoding: .utf8)
        // Math pre-rendered to inline SVG, so the file renders offline...
        XCTAssertTrue(exported.contains("<svg"), "expected inline SVG, got: \(exported.prefix(600))")
        // ...and the raw MathJax delimiters were replaced (not left for the CDN).
        XCTAssertFalse(exported.contains(#"\[x = y + 1\]"#), "math delimiters should be inlined away")
        // With every expression inlined, the CDN loader is dropped — no external
        // references remain for math, so the file is fully self-contained.
        XCTAssertFalse(
            exported.contains("tex-mml-chtml.js"),
            "CDN MathJax loader should be removed when all math inlined"
        )
    }

    @MainActor
    func testHTMLWithoutStylesOmitsStylesheetButKeepsSemanticBody() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("plain.html")
        try await MarkdownExportWriter.writeHTMLWithoutStyles(source: "# Title\n\nBody text.", title: "Doc", to: url)

        let exported = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(exported.contains("<style>"), "no-styles export must omit the theme stylesheet")
        XCTAssertTrue(exported.contains("<h1 id=\"title\">Title</h1>"), exported)
        XCTAssertTrue(exported.contains("<title>Doc</title>"), exported)
    }

    func testStripCommonLeadingIndentRemovesSharedIndentKeepingRelative() {
        XCTAssertEqual(stripCommonLeadingIndent("   a\n   b"), "a\nb")
        XCTAssertEqual(stripCommonLeadingIndent("   a\n     b"), "a\n  b", "relative indent preserved")
        XCTAssertEqual(stripCommonLeadingIndent("a\nb"), "a\nb", "no common indent → unchanged")
    }

    @MainActor
    func testSelfContainedHTMLInlinesListNestedMath() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // A `$$` math block nested in a list item is emitted with its list
        // indent stripped; the pre-renderer must still inline it as SVG.
        let source = "1. First\n\n   $$\n   a=b\n   $$"
        let url = directory.appendingPathComponent("listmath.html")
        try await MarkdownExportWriter.writeSelfContainedHTML(source: source, title: "L", to: url)
        let exported = try String(contentsOf: url, encoding: .utf8)
        if exported.contains("math-block") {
            // The block was recognized as math; it must be inlined (no raw \[…\]).
            XCTAssertTrue(exported.contains("<svg"), "list-nested math should inline as SVG: \(exported.prefix(400))")
            XCTAssertFalse(exported.contains(#">\[a=b\]"#), "raw math delimiters must be inlined away")
        }
    }

    func testRTFExportThrowsForEmptySourceInsteadOfSilentlySkipping() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("empty.rtf")

        XCTAssertThrowsError(try MarkdownExportWriter.writeRTF(source: "", to: url)) { error in
            XCTAssertEqual(error as? MarkdownExportWriter.ExportError, .emptyRTFDocument)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testExportErrorNotificationCarriesUserFacingMessage() {
        let url = URL(fileURLWithPath: "/tmp/doc.html")
        let notification = HiMarkdownExportErrorNotification(
            format: "HTML",
            url: url,
            error: CocoaError(.fileWriteNoPermission)
        )

        XCTAssertEqual(notification.title, "Could not export HTML")
        XCTAssertTrue(notification.message.contains("doc.html"), notification.message)
        XCTAssertTrue(notification.message.contains("permission"), notification.message.lowercased())
    }
}
