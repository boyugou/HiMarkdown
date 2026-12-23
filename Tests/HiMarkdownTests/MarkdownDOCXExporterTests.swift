import AppKit
import Foundation
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The native exporter walks the parsed block model into Office Open XML, so the
/// tests extract `word/document.xml` from the produced ZIP with the system
/// `/usr/bin/unzip` (a strict, independent ZIP parser) and assert on the emitted
/// OOXML structure rather than round-tripping through an attributed string.
final class MarkdownDOCXExporterTests: XCTestCase {
    // MARK: - Package validity

    func testProducesValidDocxZip() throws {
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: "# Title\n\nBody **bold**."))
        XCTAssertEqual(Array(data.prefix(2)), [0x50, 0x4B], "should be a PK zip (.docx)")
    }

    func testRequiredPartsExtractCleanly() throws {
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: "# Title\n\nBody."))
        let url = try writeTempArchive(data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        // `[` is an unzip glob metacharacter, so the bracketed part name must be
        // escaped to match literally.
        let contentTypes = try runUnzip(["-p", url.path, #"\[Content_Types\].xml"#])
        XCTAssertTrue(contentTypes.contains("wordprocessingml.document.main+xml"))
        let document = try runUnzip(["-p", url.path, "word/document.xml"])
        XCTAssertTrue(document.contains("<w:document"))
        XCTAssertTrue(document.contains("<w:body>"))
        XCTAssertTrue(document.contains("</w:document>"))
    }

    func testEmptySourceReturnsNil() {
        XCTAssertNil(MarkdownDOCXExporter.docxData(from: ""))
    }

    // MARK: - Block constructs

    func testHeadingUsesHeadingParagraphStyle() throws {
        let document = try documentXML(from: "## A heading")
        XCTAssertTrue(document.contains("<w:pStyle w:val=\"Heading2\"/>"))
        XCTAssertTrue(document.contains("A heading"))
    }

    func testUnorderedListItemsReferenceBulletNumbering() throws {
        let document = try documentXML(from: "- a\n- b")
        // Two list paragraphs, both referencing the bullet numbering definition.
        let listParagraphs = document.components(separatedBy: "<w:numId w:val=\"1\"/>").count - 1
        XCTAssertEqual(listParagraphs, 2)
        XCTAssertTrue(document.contains("<w:ilvl w:val=\"0\"/>"))
    }

    func testOrderedListItemsReferenceDecimalNumbering() throws {
        let document = try documentXML(from: "1. first\n2. second")
        XCTAssertEqual(document.components(separatedBy: "<w:numId w:val=\"2\"/>").count - 1, 2)
    }

    func testNestedListItemRaisesIndentLevel() throws {
        let document = try documentXML(from: "- a\n  - b")
        XCTAssertTrue(document.contains("<w:ilvl w:val=\"1\"/>"))
    }

    func testTaskListEmitsCheckboxGlyphs() throws {
        let document = try documentXML(from: "- [ ] todo\n- [x] done")
        XCTAssertTrue(document.contains("\u{2610}"), "unchecked box glyph")
        XCTAssertTrue(document.contains("\u{2611}"), "checked box glyph")
    }

    func testNumberedTaskListKeepsWordNumberingAndCheckboxes() throws {
        let document = try documentXML(from: "1. [ ] Collect\n2. Label\n3. [x] Store")
        XCTAssertEqual(document.components(separatedBy: "<w:numId w:val=\"2\"/>").count - 1, 3)
        XCTAssertTrue(document.contains("\u{2610}"))
        XCTAssertTrue(document.contains("\u{2611}"))
    }

    func testTableProducesWordTable() throws {
        let document = try documentXML(from: "| a | b |\n| --- | --- |\n| 1 | 2 |")
        XCTAssertTrue(document.contains("<w:tbl>"))
        XCTAssertTrue(document.contains("<w:tblBorders>"))
        XCTAssertTrue(document.contains("<w:tr>"))
        XCTAssertTrue(document.contains("<w:tc>"))
    }

    func testCompactTrailingBackslashesKeepTheGridAtTwoColumns() throws {
        let document = try documentXML(from: "Name|Path\n---|---\n𠀀|folder\\\\|")
        XCTAssertEqual(document.components(separatedBy: "<w:gridCol ").count - 1, 2)
        XCTAssertEqual(document.components(separatedBy: "<w:tc>").count - 1, 4)
        XCTAssertTrue(document.contains("𠀀"))
    }

    func testTableHeaderCellsAreBold() throws {
        let document = try documentXML(from: "| h |\n| --- |\n| v |")
        // The header row carries a bold run property; the data row does not bold.
        XCTAssertTrue(document.contains("<w:b/>"))
    }

    func testFencedCodeBlockUsesCodeStyleAndMonospace() throws {
        let document = try documentXML(from: "```\nlet x = 1\n```")
        XCTAssertTrue(document.contains("<w:pStyle w:val=\"CodeBlock\"/>"))
        XCTAssertTrue(document.contains("let x = 1"))
    }

    func testBlockquoteUsesQuoteStyle() throws {
        let document = try documentXML(from: "> quoted text")
        XCTAssertTrue(document.contains("<w:pStyle w:val=\"Quote\"/>"))
        XCTAssertTrue(document.contains("quoted text"))
    }

    func testThematicBreakEmitsBorderedParagraph() throws {
        let document = try documentXML(from: "above\n\n---\n\nbelow")
        XCTAssertTrue(document.contains("<w:pBdr><w:bottom"))
    }

    func testBlockMathDegradesToCodeWithoutCrashing() throws {
        let document = try documentXML(from: "$$\nx = y^2\n$$")
        XCTAssertTrue(document.contains("Equation"))
        XCTAssertTrue(document.contains("x = y^2"))
    }

    func testMermaidDegradesToCodeWithoutCrashing() throws {
        let document = try documentXML(from: "```mermaid\ngraph TD; A-->B;\n```")
        XCTAssertTrue(document.contains("Mermaid"))
        XCTAssertTrue(document.contains("graph TD; A--&gt;B;"))
    }

    func testAlertRendersLabelAndBody() throws {
        let document = try documentXML(from: "> [!NOTE]\n> Be careful here.")
        XCTAssertTrue(document.contains("Note"))
        XCTAssertTrue(document.contains("Be careful here."))
    }

    func testFrontMatterRendersBeforeBody() throws {
        let document = try documentXML(from: "---\ntitle: X\n---\n\nBody.")
        XCTAssertTrue(document.contains("title: X"))
        XCTAssertTrue(document.contains("Body."))
        XCTAssertLessThan(document.range(of: "title: X")!.lowerBound, document.range(of: "Body.")!.lowerBound)
    }

    // MARK: - Inline runs

    func testBoldTextEmitsBoldRunProperty() throws {
        let document = try documentXML(from: "Some **strong** text.")
        XCTAssertTrue(document.contains("<w:rPr><w:b/></w:rPr>"))
        XCTAssertTrue(document.contains("strong"))
    }

    func testEmphasisEmitsItalicRunProperty() throws {
        let document = try documentXML(from: "Some _slanted_ text.")
        XCTAssertTrue(document.contains("<w:i/>"))
    }

    func testInlineCodeEmitsMonospaceRun() throws {
        let document = try documentXML(from: "Use `code` here.")
        XCTAssertTrue(document.contains("Consolas"))
        XCTAssertTrue(document.contains("code"))
    }

    func testStrikethroughEmitsStrikeRunProperty() throws {
        let document = try documentXML(from: "~~gone~~")
        XCTAssertTrue(document.contains("<w:strike/>"))
    }

    func testHighlightEmitsHighlightRunProperty() throws {
        let document = try documentXML(from: "==important==")
        XCTAssertTrue(document.contains("<w:highlight w:val=\"yellow\"/>"))
    }

    func testLinkEmitsHyperlinkRelationship() throws {
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: "[site](https://example.com)"))
        let url = try writeTempArchive(data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let document = try runUnzip(["-p", url.path, "word/document.xml"])
        XCTAssertTrue(document.contains("<w:hyperlink r:id="))
        let rels = try runUnzip(["-p", url.path, "word/_rels/document.xml.rels"])
        XCTAssertTrue(rels.contains("https://example.com"))
        XCTAssertTrue(rels.contains("TargetMode=\"External\""))
    }

    func testContentsAndFragmentLinksTargetTheExportedHeadingBookmarks() throws {
        let source = """
        # Field report

        [TOC]

        [Open the next section](#next-section) and [Open the site](https://example.com/).

        ## Next [section](https://example.com/reference)

        ## Setup 1

        ## Setup

        ## Setup

        ## 中文 标题

        [Second setup](#setup-2) and **[查看](#%E4%B8%AD%E6%96%87-%E6%A0%87%E9%A2%98)**.

        [Missing heading](#not-in-this-document).
        """
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let url = try writeTempArchive(data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let document = try XMLDocument(xmlString: runUnzip(["-p", url.path, "word/document.xml"]))
        let starts = try document.nodes(forXPath: "//*[local-name()='bookmarkStart']").compactMap { $0 as? XMLElement }
        let ends = try document.nodes(forXPath: "//*[local-name()='bookmarkEnd']").compactMap { $0 as? XMLElement }
        let names = starts.compactMap { $0.attribute(forName: "w:name")?.stringValue }
        let ids = starts.compactMap { $0.attribute(forName: "w:id")?.stringValue }
        XCTAssertEqual(names.count, 6)
        XCTAssertEqual(Set(names).count, 6)
        XCTAssertEqual(Set(ids).count, 6)
        XCTAssertEqual(ids, ends.compactMap { $0.attribute(forName: "w:id")?.stringValue })
        XCTAssertEqual(
            starts.map { $0.parent?.stringValue ?? "" },
            ["Field report", "Next section", "Setup 1", "Setup", "Setup", "中文 标题"]
        )

        let links = try document.nodes(forXPath: "//*[local-name()='hyperlink']").compactMap { $0 as? XMLElement }
        let internalLinks = links.filter { $0.attribute(forName: "w:anchor") != nil }
        let anchors = internalLinks.compactMap { $0.attribute(forName: "w:anchor")?.stringValue }
        XCTAssertEqual(Array(anchors.prefix(6)), names)
        let destinations = names.enumerated().filter { [1, 4, 5].contains($0.offset) }.map(\.element)
        XCTAssertEqual(Array(anchors.dropFirst(6)), destinations)
        XCTAssertEqual(
            internalLinks.suffix(3).compactMap(\.stringValue),
            ["Open the next section", "Second setup", "查看"]
        )
        XCTAssertFalse(internalLinks.contains { $0.attribute(forName: "r:id") != nil })
        XCTAssertEqual(
            try document.nodes(forXPath: "//*[local-name()='hyperlink']//*[local-name()='hyperlink']").count,
            0
        )
        XCTAssertFalse(links.contains { $0.stringValue == "Missing heading" })
        XCTAssertTrue(document.rootElement()?.stringValue?.contains("Missing heading") == true)
        XCTAssertEqual(links.compactMap { $0.attribute(forName: "r:id")?.stringValue }.count, 2)
        let relationships = try runUnzip(["-p", url.path, "word/_rels/document.xml.rels"])
        XCTAssertTrue(relationships.contains("https://example.com/"))
        XCTAssertTrue(relationships.contains("https://example.com/reference"))
        XCTAssertFalse(relationships.contains("Target=\"#"))
    }

    func testJavascriptLinkDropsHyperlinkButKeepsText() throws {
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: "[x](javascript:alert(1))"))
        let url = try writeTempArchive(data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let document = try runUnzip(["-p", url.path, "word/document.xml"])
        XCTAssertFalse(document.contains("<w:hyperlink"))
        XCTAssertTrue(document.contains(">x</w:t>") || document.contains(">x<"))
    }

    func testFootnoteReferenceIsSuperscriptNumber() throws {
        let document = try documentXML(from: "Text[^a].\n\n[^a]: The note.")
        XCTAssertTrue(document.contains("<w:vertAlign w:val=\"superscript\"/>"))
        XCTAssertTrue(document.contains("The note."))
    }

    func testNotesCountInTheOrderOfTheText() throws {
        let words = try documentWords(from: """
        First[^b], second[^a] and none[^c].

        [^a]: Note of the second.
        [^b]: Note of the first,

            with a second paragraph.
        [^d]: A note without a reference.
        """)
        XCTAssertTrue(words.contains("First1, second2 and none[^c]."), words)
        let first = try XCTUnwrap(words.range(of: "Note of the first,"))
        let more = try XCTUnwrap(words.range(of: "with a second paragraph."))
        let second = try XCTUnwrap(words.range(of: "Note of the second."))
        XCTAssertLessThan(first.lowerBound, more.lowerBound)
        XCTAssertLessThan(more.lowerBound, second.lowerBound)
        XCTAssertFalse(words.contains("without a reference"))
    }

    func testWikilinkRendersDisplayText() throws {
        let document = try documentXML(from: "See [[Target Page|the page]].")
        XCTAssertTrue(document.contains("the page"))
        XCTAssertFalse(document.contains("[["))
    }

    func testXMLSpecialCharactersAreEscaped() throws {
        let document = try documentXML(from: "a < b & c > d \"quote\"")
        XCTAssertTrue(document.contains("a &lt; b &amp; c &gt; d"))
        XCTAssertFalse(document.contains("a < b"))
    }

    func testNestedEmphasisProducesBoldItalicRun() throws {
        let document = try documentXML(from: "**bold _and italic_**")
        // The inner run carries both bold and italic properties.
        XCTAssertTrue(document.contains("<w:b/><w:i/>") || document.contains("<w:i/><w:b/>"))
    }

    // MARK: - XML well-formedness

    func testDocumentXMLStaysWellFormedForAdversarialContent() throws {
        // A malformed word/document.xml makes Word reject the file as corrupt.
        // Exercise the content classes that have produced (or could produce)
        // invalid XML: control characters, the BMP noncharacters U+FFFE/U+FFFF,
        // bare XML metacharacters, and supplementary-plane scalars — across the
        // block and inline contexts that emit run text.
        let cases: [String] = [
            "Control \u{0000}\u{0008}\u{000B}\u{000C}\u{001F} chars",
            "Noncharacters a\u{FFFE}b\u{FFFF}c",
            "XML metachars: < > & \" ' in <prose>",
            "# Heading with & < > \" '",
            "- list & item < with > metachars",
            "| a & b | c < d |\n| --- | --- |\n| 1 \" 2 | 3 ' 4 |",
            "```\ncode & < > \" ' \u{0007}\n```",
            "Link [t & <x>](https://e.com/?a=1&b=2 \"ti<t>le\")",
            "Emoji 😀 and supplementary \u{1F600}\u{1FFFF} text",
            "Mixed **bold & <i>** `code & <x>` and ~~s & t~~",
            "Footnote ref[^1]\n\n[^1]: note & <x> text",
            "Math $a < b & c$ inline",
        ]
        for source in cases {
            let xml = try documentXML(from: source)
            assertXMLWellFormed(xml, label: "document.xml for \(source.debugDescription)")
        }
    }

    private func assertXMLWellFormed(_ xml: String, label: String) {
        let parser = XMLParser(data: Data(xml.utf8))
        XCTAssertTrue(
            parser.parse(),
            "\(label) is not well-formed XML: \(parser.parserError?.localizedDescription ?? "unknown") at line \(parser.lineNumber)"
        )
    }

    // MARK: - Helpers

    func testNestedVertAlignEmitsSingleElementPerRun() throws {
        // `~x~` subscript nesting `^y^` superscript: the inner run must carry at
        // most one w:vertAlign (ECMA-376 CT_RPr maxOccurs=1) — two siblings are
        // schema-invalid and Word "repairs" (corrupts) the file. Innermost wins.
        let xml = try documentXML(from: "~a^b^~")
        XCTAssertFalse(
            xml.contains(#"<w:vertAlign w:val="superscript"/><w:vertAlign w:val="subscript"/>"#),
            "a run may carry at most one w:vertAlign: \(xml)"
        )
        XCTAssertFalse(
            xml.contains(#"<w:vertAlign w:val="subscript"/><w:vertAlign w:val="superscript"/>"#),
            "a run may carry at most one w:vertAlign"
        )
        // The innermost level wins: `b` is superscript.
        XCTAssertTrue(
            xml.contains(#"<w:vertAlign w:val="superscript"/></w:rPr><w:t xml:space="preserve">b</w:t>"#),
            xml
        )
    }

    func testNonHyperlinkLinkDropsHyperlinkStyle() throws {
        // A relative target produces no w:hyperlink relationship, so its text must
        // not carry the Hyperlink character style (a blue/underlined run that
        // isn't clickable would mislead).
        let relative = try documentXML(from: "[doc](other.md)")
        XCTAssertFalse(relative.contains("<w:hyperlink"), relative)
        XCTAssertFalse(relative.contains(#"<w:rStyle w:val="Hyperlink"/>"#), relative)
        // A real external link keeps both the relationship and the style.
        let external = try documentXML(from: "[x](https://example.com)")
        XCTAssertTrue(external.contains("<w:hyperlink"), external)
        XCTAssertTrue(external.contains(#"<w:rStyle w:val="Hyperlink"/>"#), external)
    }

    /// The text of the document, one line for each paragraph.
    private func documentWords(from source: String) throws -> String {
        try documentXML(from: source)
            .replacingOccurrences(of: "</w:p>", with: "\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    private func documentXML(from source: String) throws -> String {
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let url = try writeTempArchive(data)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return try runUnzip(["-p", url.path, "word/document.xml"])
    }

    private func writeTempArchive(_ data: Data) throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("MarkdownDOCXExporterTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("export.docx")
        try data.write(to: url)
        return url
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

/// Relative and percent-encoded image destinations — exactly what the app's
/// own image drop writes (`images/photo.png`, `my%20pic.png`) — must embed
/// when the exporter knows the document's folder, not degrade to alt text.
final class MarkdownDOCXExporterImageResolutionTests: XCTestCase {
    func testRelativeAndPercentEncodedImagesEmbedAgainstTheDocumentFolder() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("DOCXImageResolution-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent("images"), withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try Self.tinyPNG()
        try png.write(to: dir.appendingPathComponent("images/photo.png"))
        try png.write(to: dir.appendingPathComponent("my pic.png"))

        let source = "![photo](images/photo.png)\n\n![pic](my%20pic.png)\n"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source, imageBaseURL: dir))
        let xml = try Self.entry(in: data, named: "word/document.xml")
        XCTAssertEqual(xml.components(separatedBy: "<a:blip").count - 1, 2)
        XCTAssertFalse(xml.contains("[image: photo]"))
    }

    private static func tinyPNG() throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private static func entry(in archive: Data, named name: String) throws -> String {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("DOCXImageResolutionUnzip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("export.docx")
        try archive.write(to: url)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, name]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

/// OOXML numbering counters are document-global per (numId, ilvl): a second
/// ordered list reusing the first list's numId continues 3., 4. instead of
/// restarting. Each ordered-list run gets its own w:num instance, with a
/// startOverride carrying the list's literal start number.
final class MarkdownDOCXExporterOrderedNumberingTests: XCTestCase {
    func testSeparateOrderedListsGetSeparateNumInstances() throws {
        let source = "1. alpha\n2. beta\n\nBetween.\n\n1. gamma\n2. delta\n"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let document = try Self.entry(in: data, named: "word/document.xml")
        let numbering = try Self.entry(in: data, named: "word/numbering.xml")

        XCTAssertTrue(document.contains("<w:numId w:val=\"2\"/>"))
        XCTAssertTrue(document.contains("<w:numId w:val=\"3\"/>"), "the second list restarts under its own instance")
        XCTAssertTrue(numbering.contains("<w:num w:numId=\"3\">"))
    }

    func testOrderedListStartNumberIsHonored() throws {
        let source = "5. five\n6. six\n"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let numbering = try Self.entry(in: data, named: "word/numbering.xml")
        XCTAssertTrue(numbering.contains("<w:startOverride w:val=\"5\"/>"))
    }

    func testTaskNumberingRestartsAfterMixedListMarkers() throws {
        let source = "9. [ ] Start\n- [ ] Interrupt\n20. [x] Restart\n13) [ ] Parenthesis"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let document = try Self.entry(in: data, named: "word/document.xml")
        let numbering = try Self.entry(in: data, named: "word/numbering.xml")
        XCTAssertTrue(document.contains("<w:numId w:val=\"3\"/>"))
        XCTAssertTrue(document.contains("<w:numId w:val=\"4\"/>"))
        XCTAssertTrue(numbering.contains("<w:startOverride w:val=\"20\"/>"))
        XCTAssertTrue(numbering.contains("<w:num w:numId=\"4\"><w:abstractNumId w:val=\"2\"/>"))
        XCTAssertTrue(numbering.contains("<w:startOverride w:val=\"13\"/>"))
    }

    private static func entry(in archive: Data, named name: String) throws -> String {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("DOCXNumbering-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("export.docx")
        try archive.write(to: url)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, name]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}

extension MarkdownDOCXExporterImageResolutionTests {
    func testRootUrlFrontMatterRootsAbsolutePathsForEmbedding() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("DOCXRootURL-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent("images"), withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: dir) }
        try Self.tinyPNG().write(to: dir.appendingPathComponent("images/photo.png"))

        let source = "---\nroot-url: .\n---\n\n![photo](/images/photo.png)\n"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source, imageBaseURL: dir))
        let xml = try Self.entry(in: data, named: "word/document.xml")
        XCTAssertTrue(xml.contains("<a:blip"), "the rooted image embeds: alt fallback would carry [image: photo]")
    }
}

extension MarkdownDOCXExporterOrderedNumberingTests {
    func testTableEmitsSchemaRequiredGrid() throws {
        let source = "| A | B |\n|---|---|\n| 1 | 2 |\n"
        let data = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
        let xml = try Self.entry(in: data, named: "word/document.xml")
        XCTAssertTrue(xml.contains("<w:tblGrid><w:gridCol"), "CT_Tbl requires w:tblGrid between tblPr and rows")
        XCTAssertEqual(xml.components(separatedBy: "<w:gridCol").count - 1, 2)
    }
}
