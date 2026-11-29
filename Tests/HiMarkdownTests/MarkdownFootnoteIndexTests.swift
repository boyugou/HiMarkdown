import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFootnoteIndexTests: XCTestCase {
    private func index(_ source: String) -> [String: String] {
        MarkdownFootnoteIndex.definitionsByLabel(in: MarkdownParser().parse(source))
    }

    func testSingleDefinitionMapsLabelToBody() {
        XCTAssertEqual(index("[^1]: First note"), ["1": "First note"])
    }

    func testPreservesRawInlineMarkup() {
        XCTAssertEqual(index("[^abc]: Note with **bold**"), ["abc": "Note with **bold**"])
    }

    func testDocumentWithoutDefinitionsReturnsEmptyMap() {
        XCTAssertTrue(index("Just a paragraph with [^1] reference.").isEmpty)
    }

    func testEmptyLabelDefinitionIsNotClassifiedAsFootnoteDefinition() {
        // `[^]: text` has an empty label the footnote index drops, so it must not
        // be styled as a footnote definition (it would be a never-navigable
        // de-emphasized block); it falls through to a plain paragraph.
        let blocks = MarkdownParser().parse("[^]: orphan body").blocks
        XCTAssertFalse(blocks.contains {
            if case .footnoteDefinition = $0.kind { return true } else { return false }
        })
        XCTAssertTrue(index("[^]: orphan body").isEmpty)
    }

    func testFirstDefinitionWinsForDuplicateLabel() {
        let result = index("[^x]: first\n[^x]: second")
        XCTAssertEqual(result, ["x": "first"])
    }

    func testMultipleDistinctLabels() {
        let result = index("[^a]: alpha\n[^b]: beta")
        XCTAssertEqual(result["a"], "alpha")
        XCTAssertEqual(result["b"], "beta")
        XCTAssertEqual(result.count, 2)
    }

    func testIndentedContinuationLinesJoinDefinitionBody() {
        let source = """
        Body with note.[^1]

        [^1]: First paragraph.
            Continued detail.
            Another detail.
        """

        XCTAssertEqual(
            index(source)["1"],
            "First paragraph.\nContinued detail.\nAnother detail."
        )
    }

    func testMultiParagraphContinuationPreservesParagraphBreakInPreviewBody() {
        let source = """
        Body with note.[^1]

        [^1]: First paragraph.

            Second paragraph.
        """

        XCTAssertEqual(
            index(source)["1"],
            "First paragraph.\n\nSecond paragraph."
        )
    }
}
