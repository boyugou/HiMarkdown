import XCTest
@testable import MarkdownExport
@testable import MarkdownRender

/// Verifies `MarkdownEPUBExporter` produces a structurally valid EPUB 3:
/// `mimetype` first and uncompressed, the required container/package/nav/content
/// entries present and non-empty, the title XML-escaped into the OPF, the
/// content document XML-parseable (well-formedness), and the nav listing the
/// document's headings. Extraction goes through the system `/usr/bin/unzip` so
/// an independent ZIP parser confirms the archive's headers, central directory,
/// and CRCs are valid.
@MainActor
final class MarkdownEPUBExporterTests: XCTestCase {
    private let sampleSource = """
    # Quarterly Report

    A short **bold** intro paragraph with some _emphasis_.

    ## Highlights

    - First item
    - Second item
    - Third item

    ## Numbers

    | Metric | Value |
    | --- | --- |
    | Revenue | 100 |
    | Cost | 40 |

    ### Footnote area

    Done.
    """

    func testEmptySourceReturnsNil() async {
        let data = await MarkdownEPUBExporter.epubData(from: "", title: "X")
        XCTAssertNil(data)
    }

    func testArchiveBeginsWithZipMagic() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
    }

    func testMimetypeIsFirstEntryWithExactContent() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)

        // The first local file header's name must be `mimetype`. Local header
        // layout: 30 fixed bytes, then the file name. Name length is the
        // 16-bit LE field at offset 26.
        let bytes = [UInt8](data)
        let nameLength = Int(bytes[26]) | (Int(bytes[27]) << 8)
        let nameStart = 30
        let name = String(bytes: bytes[nameStart..<(nameStart + nameLength)], encoding: .utf8)
        XCTAssertEqual(name, "mimetype")

        let extracted = try extract(data, entry: "mimetype")
        XCTAssertEqual(extracted, "application/epub+zip")
    }

    func testRequiredEntriesExtractAndAreNonEmpty() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)
        for entry in ["META-INF/container.xml", "OEBPS/content.opf", "OEBPS/nav.xhtml", "OEBPS/content.xhtml"] {
            let contents = try extract(data, entry: entry)
            XCTAssertFalse(contents.isEmpty, "\(entry) extracted empty")
        }
    }

    func testContainerPointsAtPackageDocument() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)
        let container = try extract(data, entry: "META-INF/container.xml")
        XCTAssertTrue(container.contains("full-path=\"OEBPS/content.opf\""))
    }

    func testPackageDocumentCarriesEscapedTitleAndSpine() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Tom & Jerry <Vol 1>")
        let data = try XCTUnwrap(renderedData)
        let opf = try extract(data, entry: "OEBPS/content.opf")
        XCTAssertTrue(opf.contains("<dc:title>Tom &amp; Jerry &lt;Vol 1&gt;</dc:title>"))
        XCTAssertTrue(opf.contains("<spine>"))
        XCTAssertTrue(opf.contains("<itemref idref=\"content\"/>"))
        XCTAssertTrue(opf.contains("properties=\"nav\""))
        XCTAssertTrue(opf.contains("urn:uuid:"))
    }

    func testContentDocumentContainsTextAndIsXMLParseable() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)
        let content = try extract(data, entry: "OEBPS/content.xhtml")

        XCTAssertTrue(content.contains("Quarterly Report"))
        XCTAssertTrue(content.contains("<strong>bold</strong>"))
        XCTAssertTrue(content.contains("<table>"))
        XCTAssertTrue(content.contains("First item"))

        assertXMLWellFormed(content, label: "content.xhtml")
    }

    func testMathDocumentContentStaysWellFormed() async throws {
        // An EPUB reader runs no MathJax script, so both inline and block math
        // must be pre-rendered to inline SVG by the offline JavaScriptCore
        // renderer (which works headlessly — see MathJaxSVGRendererTests), and
        // the embedded SVG must keep the content document well-formed XML.
        let source = """
        # Math

        Inline $e^{i\\pi} + 1 = 0$ in a sentence.

        $$
        \\int_0^1 x^2 \\, dx = \\frac{1}{3}
        $$
        """
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "Math")
        let data = try XCTUnwrap(renderedData)
        let content = try extract(data, entry: "OEBPS/content.xhtml")
        // Both equations must inline as SVG; the raw LaTeX delimiters the body
        // emitted (`\(`/`\[`) must be consumed by the substitution, not leaked.
        let svgCount = content.components(separatedBy: "<svg").count - 1
        XCTAssertGreaterThanOrEqual(svgCount, 2, "inline and block math must both render to SVG; got \(svgCount)")
        XCTAssertFalse(content.contains(#"\("#), "inline math LaTeX delimiter leaked unrendered")
        XCTAssertFalse(content.contains(#"\["#), "block math LaTeX delimiter leaked unrendered")
        assertXMLWellFormed(content, label: "content.xhtml with math")
    }

    func testRawHTMLBlockWithUnquotedAttributeStaysWellFormed() async throws {
        // A raw HTML block with author-written unquoted attribute values (valid
        // HTML, invalid XML) must be quoted so content.xhtml still parses.
        let source = "# Title\n\n<p align=center>Centered</p>\n\n<table>\n<tr><td colspan=2>cell</td></tr>\n</table>"
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "T")
        let data = try XCTUnwrap(renderedData)
        let content = try extract(data, entry: "OEBPS/content.xhtml")
        XCTAssertTrue(content.contains("align=\"center\""), content)
        XCTAssertTrue(content.contains("colspan=\"2\""), content)
        assertXMLWellFormed(content, label: "content.xhtml")
    }

    func testNavListsHeadings() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: sampleSource, title: "Report")
        let data = try XCTUnwrap(renderedData)
        let nav = try extract(data, entry: "OEBPS/nav.xhtml")

        XCTAssertTrue(nav.contains("epub:type=\"toc\""))
        XCTAssertTrue(nav.contains(">Quarterly Report<"))
        XCTAssertTrue(nav.contains(">Highlights<"))
        XCTAssertTrue(nav.contains(">Numbers<"))
        XCTAssertTrue(nav.contains("content.xhtml#highlights"))
        assertXMLWellFormed(nav, label: "nav.xhtml")
    }

    func testDuplicateHeadingTextGetsUniqueResolvableNavAnchors() async throws {
        // Repeated heading text must produce distinct anchors in both the nav and
        // the content document, and every nav link must resolve to a real id, or
        // the TOC jumps to the wrong (or no) section. Both sides route through
        // MarkdownHeadingSlug.uniqueAnchorSlug, so they must agree.
        let source = "# Intro\n\n## Details\n\na\n\n## Details\n\nb\n\n## Details\n\nc\n"
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "D")
        let data = try XCTUnwrap(renderedData)
        let nav = try extract(data, entry: "OEBPS/nav.xhtml")
        let content = try extract(data, entry: "OEBPS/content.xhtml")

        func captures(_ s: String, _ pattern: String) -> [String] {
            let re = try! NSRegularExpression(pattern: pattern)
            return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
                Range($0.range(at: 1), in: s).map { String(s[$0]) }
            }
        }
        let navAnchors = captures(nav, #"content\.xhtml#([A-Za-z0-9_-]+)"#)
        let contentIds = Set(captures(content, #"id=\"([A-Za-z0-9_-]+)\""#))

        let detailAnchors = navAnchors.filter { $0.hasPrefix("details") }
        XCTAssertEqual(
            detailAnchors,
            ["details", "details-1", "details-2"],
            "duplicate headings must get suffixed anchors"
        )
        for anchor in navAnchors {
            XCTAssertTrue(contentIds.contains(anchor), "nav anchor #\(anchor) has no matching content id")
        }
    }

    func testContentDocumentStripsXMLIllegalControlCharacters() async throws {
        // A source carrying XML-1.0-illegal control characters (vertical tab,
        // form feed, backspace) — reachable from a file authored elsewhere, since
        // file load does not strip controls — must not make content.xhtml
        // non-well-formed.
        let source = "# Title\u{000B}\n\nBody\u{000C}with\u{0008}controls."
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "Ctrl")
        let data = try XCTUnwrap(renderedData)
        let content = try extract(data, entry: "OEBPS/content.xhtml")

        XCTAssertFalse(content.unicodeScalars.contains { $0.value == 0x0B || $0.value == 0x0C || $0.value == 0x08 })
        assertXMLWellFormed(content, label: "content.xhtml with control chars")
    }

    func testNavUsesSingleRootListWhenDeeperHeadingPrecedesShallower() async throws {
        // An H2 before any H1 must not produce two sibling top-level <ol>s (which
        // violates the EPUB 3 nav content model); both become root-level siblings
        // inside a single <ol>.
        let source = "## Sub first\n\nbody\n\n# Top later\n\nmore"
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "Nav")
        let data = try XCTUnwrap(renderedData)
        let nav = try extract(data, entry: "OEBPS/nav.xhtml")

        XCTAssertEqual(
            nav.components(separatedBy: "<ol>").count - 1,
            1,
            "nav must contain exactly one root <ol>: \(nav)"
        )
        assertXMLWellFormed(nav, label: "nav.xhtml (deeper-before-shallower)")
    }

    func testNavWithoutHeadingsHasSingleEntry() async throws {
        let renderedData = await MarkdownEPUBExporter.epubData(from: "Just a paragraph, no headings.", title: "Plain")
        let data = try XCTUnwrap(renderedData)
        let nav = try extract(data, entry: "OEBPS/nav.xhtml")
        XCTAssertTrue(nav.contains("<a href=\"content.xhtml\">Plain</a>"))
        assertXMLWellFormed(nav, label: "nav.xhtml (no headings)")
    }

    func testContentXHTMLStaysWellFormedForAdversarialContent() async throws {
        // EPUB content.xhtml is XHTML (well-formed XML required), so XML-illegal
        // control characters and the BMP noncharacters U+FFFE/U+FFFF must be
        // dropped and metacharacters escaped, or the EPUB is invalid.
        let cases: [String] = [
            "Control \u{0000}\u{0008}\u{000B}\u{000C}\u{001F} chars",
            "Noncharacters a\u{FFFE}b\u{FFFF}c and bell \u{0007}",
            "XML metachars: < > & \" ' in <prose>",
            "| a & b | c < d |\n| --- | --- |\n| 1 \" 2 | 3 ' 4 |",
            "```\ncode & < > \u{0007}\n```",
            "Link [t & <x>](https://e.com/?a=1&b=2)",
            "Emoji 😀 and supplementary \u{1F600}\u{1FFFF} text",
        ]
        for source in cases {
            let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "Adversarial")
            let data = try XCTUnwrap(renderedData)
            let content = try extract(data, entry: "OEBPS/content.xhtml")
            assertXMLWellFormed(content, label: "content.xhtml for \(source.debugDescription)")
        }
    }

    func testWellFormednessNormalizesVoidElementsAndEntities() async throws {
        // A document exercising `<hr>`, `<br>` (hard break), a task list
        // (`<input ... disabled>`), an image (`<img ...>`), and a named entity
        // in prose (`&copy;`) — all HTML5 shapes XML rejects raw.
        let source = """
        # Title

        Line one\\
        Line two

        ---

        - [x] done task
        - [ ] open task

        ![alt text](image.png)

        Copyright &copy; 2026.
        """
        let renderedData = await MarkdownEPUBExporter.epubData(from: source, title: "Edge")
        let data = try XCTUnwrap(renderedData)
        let content = try extract(data, entry: "OEBPS/content.xhtml")
        assertXMLWellFormed(content, label: "content.xhtml (edge cases)")
        XCTAssertTrue(content.contains("<hr/>") || content.contains("<hr />"))
        XCTAssertFalse(content.contains("&copy;"), "named entity should be normalized to numeric")
    }

    // MARK: - Helpers

    func testEPUBReturnsToBothOccurrencesOfASharedFootnote() async throws {
        let source = "# 第一章\n\nFirst occurrence[^实地记录].\n\n# 第二章\n\nSecond occurrence[^实地记录].\n\n[^实地记录]: Shared note."
        let output = await MarkdownEPUBExporter.epubData(from: source, title: "Notes")
        let content = try extract(XCTUnwrap(output), entry: "OEBPS/content.xhtml")
        let xml = try XMLDocument(xmlString: content, options: [])
        let references = try xml.nodes(forXPath: "//*[local-name()='sup'][*[@href='#fn:1']]/@id")
            .compactMap(\.stringValue)
        let backlinks = try xml.nodes(forXPath: "//*[@id='fn:1']/*[@class='footnote-backref']/@href")
            .compactMap { $0.stringValue.map { String($0.dropFirst()) } }
        XCTAssertEqual(references, ["fnref:1:1", "fnref:1:2"])
        XCTAssertEqual(backlinks, references)
    }

    private func assertXMLWellFormed(_ xml: String, label: String) {
        let parser = XMLParser(data: Data(xml.utf8))
        let success = parser.parse()
        XCTAssertTrue(
            success,
            "\(label) is not well-formed XML: \(parser.parserError?.localizedDescription ?? "unknown") at line \(parser.lineNumber)"
        )
    }

    private func extract(_ data: Data, entry: String) throws -> String {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MarkdownEPUBExporterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let epubURL = dir.appendingPathComponent("book.epub")
        try data.write(to: epubURL)
        return try runUnzip(["-p", epubURL.path, entry])
    }

    private func runUnzip(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "unzip failed for \(arguments)")
        return String(data: data, encoding: .utf8) ?? ""
    }
}
