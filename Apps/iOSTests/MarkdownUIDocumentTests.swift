import XCTest
@testable import HiMarkdowniOS

/// Verifies the `.md` document bridges bytes to source faithfully and preserves
/// the file's original line ending across a load/save round trip.
final class MarkdownUIDocumentTests: XCTestCase {
    private func document() -> MarkdownUIDocument {
        MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/tmp/himarkdown-test.md"))
    }

    func testLoadNormalizesToLF() throws {
        let doc = document()
        try doc.load(fromContents: Data("a\r\nb\r\n".utf8), ofType: "net.daringfireball.markdown")
        XCTAssertEqual(doc.source, "a\nb\n")
    }

    func testCRLFRoundTripsPreserved() throws {
        let doc = document()
        try doc.load(fromContents: Data("a\r\nb".utf8), ofType: nil)
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        XCTAssertEqual(
            String(decoding: out, as: UTF8.self),
            "a\r\nb",
            "A CRLF document should be written back with CRLF endings"
        )
    }

    func testLFDocumentStaysLF() throws {
        let doc = document()
        try doc.load(fromContents: Data("a\nb\n".utf8), ofType: nil)
        doc.source = "a\nb\nc\n"
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        XCTAssertEqual(String(decoding: out, as: UTF8.self), "a\nb\nc\n")
    }

    func testUnicodeFileWithMixedEndingsSavesAsLFWithoutChangingOtherBytes() throws {
        let doc = document()
        let bom = Data([0xEF, 0xBB, 0xBF])
        let source = "e\u{301}\r\n👩🏽‍💻\r漢\u{0}\u{2028}\n"
        let expected = Data("e\u{301}\n👩🏽‍💻\n漢\u{0}\u{2028}\n".utf8)
        try doc.load(fromContents: bom + Data(source.utf8), ofType: nil)
        XCTAssertEqual(Data(doc.source.utf8), expected)
        XCTAssertEqual(try doc.contents(forType: "public.plain-text") as? Data, bom + expected)
    }

    func testEmptyContentsIsEmptySource() throws {
        let doc = document()
        try doc.load(fromContents: Data(), ofType: nil)
        XCTAssertEqual(doc.source, "")
    }

    func testInvalidUTF8FailsClosedRatherThanCorrupting() {
        let doc = document()
        // A lone 0xFF is not valid UTF-8: load must throw, not lossily decode to
        // U+FFFD and then overwrite the file with the replacement characters.
        XCTAssertThrowsError(try doc.load(fromContents: Data([0x41, 0xFF, 0x42]), ofType: nil))
    }

    func testTruncatedCodeUnitsFailToOpen() {
        for bytes: [UInt8] in [[0xff, 0xfe, 0x41, 0, 0x62], [0xfe, 0xff, 0, 0x41, 0x62],
                               [0xff, 0xfe, 0, 0, 0x41, 0, 0, 0, 0x62], [0, 0, 0xfe, 0xff, 0x62]] {
            XCTAssertThrowsError(try document().load(fromContents: Data(bytes), ofType: nil))
        }
    }

    func testByteOrderMarkFollowedByLiteralZeroWidthSpaceRoundTrips() throws {
        let bom = Data([0xef, 0xbb, 0xbf])
        let original = bom + bom + Data("title".utf8)
        let doc = document()
        try doc.load(fromContents: original, ofType: nil)
        XCTAssertEqual(Array(doc.source.utf8), Array(original.dropFirst(bom.count)))
        XCTAssertEqual(try doc.contents(forType: "public.plain-text") as? Data, original)
    }

    func testUTF8BOMIsStrippedOnLoad() throws {
        let doc = document()
        try doc.load(fromContents: Data([0xEF, 0xBB, 0xBF]) + Data("# Title\n".utf8), ofType: nil)
        XCTAssertEqual(doc.source, "# Title\n", "the UTF-8 BOM is stripped from the source")
    }

    func testUTF16LittleEndianBOMDecodes() throws {
        let doc = document()
        let body = try XCTUnwrap("hi\n".data(using: .utf16LittleEndian))
        try doc.load(fromContents: Data([0xFF, 0xFE]) + body, ofType: nil)
        XCTAssertEqual(doc.source, "hi\n", "a UTF-16 LE BOM file decodes instead of failing")
    }

    func testUTF8BOMIsReEmittedOnSave() throws {
        // A UTF-8-with-BOM file must keep its BOM on save, not be downgraded to
        // UTF-8-without-BOM (which silently changes the file's bytes).
        let doc = document()
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("# Title\n".utf8)
        try doc.load(fromContents: original, ofType: nil)
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        XCTAssertEqual(out, original, "a UTF-8 BOM file is re-saved with its BOM")
    }

    func testUTF16LittleEndianFileRoundTripsBytesOnSave() throws {
        // The headline encoding bug: a UTF-16 file edited on iOS was rewritten as
        // UTF-8, halving its size and dropping the BOM. It must stay UTF-16 LE.
        let doc = document()
        let original = Data([0xFF, 0xFE]) + (try XCTUnwrap("hi\n".data(using: .utf16LittleEndian)))
        try doc.load(fromContents: original, ofType: nil)
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        XCTAssertEqual(out, original, "a UTF-16 LE file is re-saved as UTF-16 LE, not downgraded to UTF-8")
    }

    func testUTF16BigEndianFileRoundTripsBytesOnSave() throws {
        let doc = document()
        let original = Data([0xFE, 0xFF]) + (try XCTUnwrap("hi\n".data(using: .utf16BigEndian)))
        try doc.load(fromContents: original, ofType: nil)
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        XCTAssertEqual(out, original)
    }

    func testEditedUTF16FileStaysUTF16OnSave() throws {
        let doc = document()
        try doc.load(
            fromContents: Data([0xFF, 0xFE]) + (try XCTUnwrap("a\n".data(using: .utf16LittleEndian))),
            ofType: nil
        )
        doc.source = "a\nb\n"
        let out = try XCTUnwrap(doc.contents(forType: "public.plain-text") as? Data)
        let expected = Data([0xFF, 0xFE]) + (try XCTUnwrap("a\nb\n".data(using: .utf16LittleEndian)))
        XCTAssertEqual(out, expected, "editing a UTF-16 file keeps it UTF-16 on save")
    }
}

/// Rendered exports through the shared MarkdownExport emitters.
@MainActor
final class DocumentExportTests: XCTestCase {
    func testHTMLExportProducesASelfContainedDocument() async throws {
        let url = try await DocumentExport.htmlFileURL(
            source: "# Title\n\nBody **bold**.\n",
            title: "Sample",
            documentURL: nil
        )
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(html.contains("<h1"), html.prefix(200).description)
        XCTAssertTrue(html.contains("<strong>bold</strong>"))
    }

    /// Export fidelity: rich constructs must render to their HTML equivalents,
    /// not leak as raw Markdown/LaTeX. Math pre-renders to inline SVG (the same
    /// path the PDF export prints), tables become real tables, and fenced code
    /// becomes a code block.
    func testHTMLExportRendersMathTableAndCodeFaithfully() async throws {
        let source = """
        # Heading

        Inline math $\\frac{a}{b}$ here, and a table:

        | A | B |
        | - | - |
        | 1 | 2 |

        ```swift
        let x = 1
        ```
        """
        let url = try await DocumentExport.htmlFileURL(source: source, title: "Sample", documentURL: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(html.contains("<svg"), "math should pre-render to inline SVG, not raw LaTeX")
        XCTAssertFalse(html.contains("\\frac"), "raw LaTeX must not leak into the export")
        XCTAssertTrue(html.contains("<table"), "a pipe table should render as an HTML table")
        XCTAssertTrue(html.contains("<pre"), "a fenced code block should render as a code block")
    }

    func testHTMLExportRendersAlertCalloutsFaithfully() async throws {
        let source = "> [!NOTE]\n> A note callout.\n"
        let url = try await DocumentExport.htmlFileURL(source: source, title: "Sample", documentURL: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(html.contains("alert-note"), "a [!NOTE] callout should render with the alert-note class")
        XCTAssertFalse(html.contains("[!NOTE]"), "the raw alert marker must not leak into the export")
        XCTAssertTrue(html.contains("A note callout."), "the callout body should be present")
    }

    func testPDFExportProducesAValidPDFHeader() async throws {
        let url = try await DocumentExport.pdfFileURL(source: "# Title\n\nBody.\n", title: "Sample", documentURL: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: Array("%PDF".utf8)), "a PDF header, got \(data.prefix(8))")
        XCTAssertGreaterThan(data.count, 500)
    }

    func testHTMLExportInlinesASiblingLocalImage() async throws {
        // A relative image must inline as a data: URL so the exported HTML still
        // renders it once it leaves the document's folder — the same self-
        // containment the macOS HTML/PDF/PNG exporters provide.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownExportImageTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // A minimal valid 1x1 PNG beside the (notional) document.
        let pngBytes = try XCTUnwrap(Data(
            base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        ))
        try pngBytes.write(to: dir.appendingPathComponent("pic.png"))
        let documentURL = dir.appendingPathComponent("doc.md")

        let url = try await DocumentExport.htmlFileURL(
            source: "![alt](pic.png)\n",
            title: "Sample",
            documentURL: documentURL
        )
        defer { try? FileManager.default.removeItem(at: url) }
        let html = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(
            html.contains("data:image/png;base64,"),
            "a sibling local image should inline as a data: URL; got \(html.prefix(400))"
        )
    }
}

/// iCloud reload semantics: the second successful load pushes the new
/// source to the editor, including when the FIRST load fell back to empty.
@MainActor
final class MarkdownUIDocumentReloadTests: XCTestCase {
    func testSecondLoadPushesReloadedSource() throws {
        let document = MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/tmp/reload-test.md"))
        var reloaded: [String] = []
        document.onSourceReload = { reloaded.append($0) }

        try document.load(fromContents: Data("first\n".utf8), ofType: "net.daringfireball.markdown")
        XCTAssertEqual(reloaded, [], "the initial load is not a reload")

        try document.load(fromContents: Data("second\n".utf8), ofType: "net.daringfireball.markdown")
        let expectation = expectation(description: "reload hop")
        DispatchQueue.main.async { expectation.fulfill() }
        waitForExpectations(timeout: 2)
        XCTAssertEqual(reloaded, ["second\n"], "a remote revert pushes the new source")
    }

    func testDecodeFallbackStillConsumesTheInitialLoad() throws {
        let document = MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/tmp/reload-test2.md"))
        var reloaded: [String] = []
        document.onSourceReload = { reloaded.append($0) }

        try document.load(fromContents: NSObject(), ofType: nil) // non-Data: empty fallback
        try document.load(fromContents: Data("real\n".utf8), ofType: nil)
        let expectation = expectation(description: "reload hop")
        DispatchQueue.main.async { expectation.fulfill() }
        waitForExpectations(timeout: 2)
        XCTAssertEqual(reloaded, ["real\n"], "the fallback load still counts as the first")
    }
}
