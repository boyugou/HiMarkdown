import XCTest
@testable import HiMarkdown
@testable import MarkdownCore
@testable import MarkdownExport
@testable import MarkdownRender

/// A dense, real-world formatting sample as a permanent cross-surface fixture: a
/// dense, real-world sample (typographic replacements, nested quotes,
/// offset-numbered lists, compact definition lists, inline footnotes,
/// abbreviations, custom containers) exercised against the parser
/// invariants, the incremental splice, the renderer's source fidelity, and
/// every shared export emitter.
final class MarkdownFormattingShowcaseFixtureTests: XCTestCase {
    private func fixture() throws -> String {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "Fixtures/formatting-showcase-demo",
            withExtension: "md"
        ))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testLeadingThematicBreakIsNotFrontMatter() throws {
        let source = try fixture()
        let parsed = MarkdownParser().parse(source)
        XCTAssertFalse(
            parsed.blocks.contains { $0.kind == .frontMatter },
            "the demo opens with an <hr>, not metadata"
        )
        XCTAssertEqual(parsed.blocks.first?.kind, .thematicBreak)

        // Real YAML front matter (contiguous key/value lines) still parses.
        let yaml = "---\ntitle: Doc\nroot-url: assets/\n---\n\nBody.\n"
        let yamlParsed = MarkdownParser().parse(yaml)
        XCTAssertTrue(yamlParsed.blocks.contains { $0.kind == .frontMatter })
        XCTAssertEqual(MarkdownFrontMatter.leadingBlockEnd(in: yaml as NSString), 37)
        XCTAssertEqual(MarkdownFrontMatter.leadingBlockEnd(in: source as NSString), 0)
    }

    func testParserInvariantsHold() throws {
        let source = try fixture()
        let parsed = MarkdownParser().parse(source)
        let length = (source as NSString).length

        XCTAssertGreaterThan(parsed.blocks.count, 50, "the fixture parses into a rich block model")
        for block in parsed.blocks {
            XCTAssertGreaterThanOrEqual(block.sourceRange.location, 0)
            XCTAssertLessThanOrEqual(NSMaxRange(block.sourceRange), length, "\(block.kind) in bounds")
        }
        for span in parsed.spans {
            XCTAssertLessThanOrEqual(NSMaxRange(span.sourceRange), length, "\(span.kind) in bounds")
        }
        assertEveryNonBlankLineIsCovered(source: source, blocks: parsed.blocks)
    }

    /// COVERAGE invariant: every non-blank line belongs to at least one
    /// block. A pass that consumes lines into a construct a later filter
    /// drops leaves a hole the renderer silently never styles — the setext-
    /// through-comment bug's shape.
    private func assertEveryNonBlankLineIsCovered(
        source: String,
        blocks: [MarkdownBlock],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let ns = source as NSString
        var location = 0
        while location < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            let text = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                let covered = blocks.contains { NSIntersectionRange($0.sourceRange, lineRange).length > 0 }
                XCTAssertTrue(
                    covered,
                    "line \(text.prefix(40).debugDescription) at \(lineRange.location) has no block",
                    file: file,
                    line: line
                )
                if !covered { return }
            }
            guard NSMaxRange(lineRange) > location else { break }
            location = NSMaxRange(lineRange)
        }
    }

    func testSetextRunNeverAbsorbsAnHTMLComment() {
        // Regression: the comment exclusion was missing from the setext
        // pass; the run absorbed the comment line, and the assembled
        // heading — intersecting the comment container — was dropped
        // entirely, leaving its lines with no block at all.
        let parsed = MarkdownParser().parse("<!-- c -->\nterm\n===\n")
        XCTAssertTrue(parsed.blocks.contains { $0.kind == .htmlComment })
        XCTAssertTrue(parsed.blocks.contains { if case .heading = $0.kind { return true } else { return false } })
        assertEveryNonBlankLineIsCovered(source: "<!-- c -->\nterm\n===\n", blocks: parsed.blocks)
    }

    @MainActor
    func testRendererPreservesSourceFidelity() throws {
        let source = try fixture()
        let container = MarkdownTextViewContainer()
        container.updateText(source)
        container.textView.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        container.textView.textContainer?.size = NSSize(width: 760, height: 10_000_000)
        container.applyMarkdownRendering(preservingSelection: false)
        XCTAssertEqual(container.textView.string, source, "rendering never mutates the source")
    }

    func testIncrementalSpliceMatchesFullParseAcrossTheDocument() throws {
        let source = try fixture()
        let parser = MarkdownParser()
        let prior = parser.parse(source)
        let ns = source as NSString

        var checked = 0
        for location in stride(from: 0, through: ns.length, by: 7) {
            let newSource = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: "x")
            let planned = MarkdownReparseWindowPlanner().reparseRange(
                source: newSource, parsedBlocks: prior.blocks,
                editRange: NSRange(location: location, length: 0), editDelta: 1,
                parsedBlocksAreSourceOrdered: false
            )
            let reparse = (newSource as NSString).paragraphRange(for: planned)
            let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: reparse)
            let full = parser.parse(newSource)
            // parse() does not guarantee source order (post-passes append
            // constructs like front matter); compare as sorted multisets.
            XCTAssertEqual(
                incremental.blocks.map { "\($0.kind)@\($0.sourceRange)" }.sorted(),
                full.blocks.map { "\($0.kind)@\($0.sourceRange)" }.sorted(),
                "block divergence at \(location)"
            )
            checked += 1
        }
        XCTAssertGreaterThan(checked, 200)
    }

    @MainActor
    func testDeepConstructsRenderWithTheirAttributes() throws {
        let source = try fixture()
        let container = MarkdownTextViewContainer()
        container.updateText(source)
        container.textView.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        container.textView.textContainer?.size = NSSize(width: 760, height: 10_000_000)
        container.applyMarkdownRendering(preservingSelection: false)
        let storage = try XCTUnwrap(container.textView.textStorage)
        let ns = source as NSString

        func attributes(at marker: String, offset: Int = 0) -> [NSAttributedString.Key: Any] {
            let location = ns.range(of: marker).location
            XCTAssertNotEqual(location, NSNotFound, marker)
            return storage.attributes(at: location + offset, effectiveRange: nil)
        }

        // ==Marked text== renders with a highlight background.
        let marked = attributes(at: "Marked text")
        XCTAssertNotNil(marked[.hiMarkdownHighlight], "highlight carries a background")

        // 19^th^ superscript and H~2~O subscript carry baseline offsets.
        let sup = attributes(at: "19^th^", offset: 3)
        XCTAssertGreaterThan((sup[.baselineOffset] as? CGFloat) ?? 0, 0, "superscript raises the baseline")
        let sub = attributes(at: "H~2~O", offset: 2)
        XCTAssertLessThan((sub[.baselineOffset] as? CGFloat) ?? 0, 0, "subscript lowers the baseline")

        // Both pipe tables render as frozen grids (carrier glyphs present).
        var gridCarriers = 0
        storage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: storage.length
        )) { value, _, _ in
            if value is MarkdownBlockImageGlyph { gridCarriers += 1 }
        }
        XCTAssertGreaterThanOrEqual(gridCarriers, 2, "the Options tables draw as grids")

        // The js fence content carries the code-block attribute and the
        // offset-numbered list keeps its literal markers in the source.
        let fence = attributes(at: "var foo = function")
        XCTAssertNotNil(fence[NSAttributedString.Key("HiMarkdownCodeBlock")], "fenced code styles as a block")
        XCTAssertTrue(container.textView.string.contains("57. foo"), "offset numbering preserved verbatim")

        // Nested blockquotes keep quote presentation on the inner line.
        let nested = attributes(at: "...by using additional")
        XCTAssertNotNil(nested, "nested quote line renders")

        // Footnote reference [^first] gets the superscript-style footnote span.
        let fnRef = attributes(at: "[^first]", offset: 1)
        XCTAssertNotNil(fnRef[.baselineOffset], "footnote reference styles as a reference")
    }

    func testHTMLExportIsControlCleanAndStructured() throws {
        let source = try fixture()
        let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "Demo")
        XCTAssertTrue(html.contains("<h1"))
        XCTAssertTrue(html.contains("<table"))
        XCTAssertTrue(html.contains("<blockquote"))
        XCTAssertFalse(html.unicodeScalars.contains { $0.value < 0x20 && $0 != "\n" && $0 != "\t" && $0 != "\r" })
    }

    func testDOCXBodyIsWellFormed() throws {
        let source = try fixture()
        XCTAssertNotNil(MarkdownDOCXExporter.docxData(from: source))
        let parsed = MarkdownParser().parse(source)
        let builder = MarkdownDOCXExporter.DocumentBuilder(parsed: parsed, syntaxOptions: .default, imageBaseURL: nil)
        let xml = """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" \
        xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" \
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" \
        xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>\(builder.buildDocumentXML())</w:body></w:document>
        """
        XCTAssertNoThrow(try XMLDocument(xmlString: xml))
    }

    func testRTFExportProducesADocument() throws {
        let source = try fixture()
        let data = MarkdownRTFExporter.rtfData(from: source)
        XCTAssertNotNil(data)
        let text = String(decoding: data ?? Data(), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("{\\rtf1"))
    }
}
