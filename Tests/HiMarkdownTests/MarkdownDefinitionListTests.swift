import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Pandoc-style definition lists: a term line directly followed by one or more
/// `:`-prefixed definition lines. A `:` line with no preceding term, or a bare
/// `:`, stays a paragraph; 4+ space indentation remains indented code.
final class MarkdownDefinitionListTests: XCTestCase {
    private func orderedBlocks(_ source: String) -> [MarkdownBlock] {
        MarkdownParser().parse(source).blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
    }

    func testTermFollowedByDefinition() {
        let blocks = orderedBlocks("Term\n: Definition")

        XCTAssertEqual(blocks.map(\.kind), [.definitionTerm, .definitionDescription])
    }

    func testDescriptionColonMarkerIsConcealedInRenderedView() {
        let source = "Term\n: A definition."
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let colonLoc = (source as NSString).range(of: ":").location
        let font = rendered.attribute(.font, at: colonLoc, effectiveRange: nil) as? NSFont
        XCTAssertLessThan(
            font?.pointSize ?? 99,
            1.0,
            "the `:` definition marker should collapse to the concealed font in the rendered view"
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testMultipleDefinitions() {
        let blocks = orderedBlocks("Term\n: a\n: b")

        XCTAssertEqual(blocks.map(\.kind), [.definitionTerm, .definitionDescription, .definitionDescription])
    }

    func testMultipleGroupsSeparatedByBlankLine() {
        let blocks = orderedBlocks("Term\n: a\n\nOther\n: b")

        XCTAssertEqual(blocks.map(\.kind), [
            .definitionTerm, .definitionDescription, .blank, .definitionTerm, .definitionDescription
        ])
    }

    func testOrphanDescriptionStaysParagraph() {
        let blocks = orderedBlocks(": text")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph])
    }

    func testDescriptionAfterBlankStaysParagraph() {
        let blocks = orderedBlocks("Term\n\n: orphan")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .blank, .paragraph])
    }

    func testBareColonStaysParagraph() {
        let blocks = orderedBlocks("Term\n:")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .paragraph])
    }

    func testDescriptionRanges() {
        let source = "Term\n: Definition text"
        let blocks = orderedBlocks(source)
        let description = blocks[1]

        XCTAssertEqual(description.kind, .definitionDescription)
        // markupRange covers the `:` + following space (indent 0 here).
        let markup = description.markupRange
        XCTAssertNotNil(markup)
        XCTAssertEqual((source as NSString).substring(with: markup!), ": ")
        XCTAssertEqual((source as NSString).substring(with: description.contentRange), "Definition text")
    }

    func testIndentedDescriptionMarkupCoversIndent() {
        let source = "Term\n   : def"
        let blocks = orderedBlocks(source)
        let description = blocks[1]

        XCTAssertEqual(description.kind, .definitionDescription)
        XCTAssertEqual((source as NSString).substring(with: description.markupRange!), "   : ")
        XCTAssertEqual((source as NSString).substring(with: description.contentRange), "def")
    }

    func testFourSpaceColonStaysIndentedCode() {
        let blocks = orderedBlocks("Term\n\n    : not a definition")

        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .blank, .indentedCodeBlock])
    }

    func testHTMLExportEmitsDefinitionList() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Term\n: a\n: b")

        XCTAssertTrue(html.contains("<dl>"))
        XCTAssertTrue(html.contains("<dt>Term</dt>"))
        XCTAssertTrue(html.contains("<dd>a</dd>"))
        XCTAssertTrue(html.contains("<dd>b</dd>"))
        XCTAssertTrue(html.contains("</dl>"))
    }
}
