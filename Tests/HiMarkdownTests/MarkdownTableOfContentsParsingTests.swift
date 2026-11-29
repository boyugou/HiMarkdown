import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTableOfContentsParsingTests: XCTestCase {
    private func blocks(in source: String) -> [MarkdownBlock] {
        MarkdownParser().parse(source).blocks
    }

    private func tocBlocks(in source: String) -> [MarkdownBlock] {
        blocks(in: source).filter { $0.kind == .tableOfContents }
    }

    func testRecognizesBareToc() {
        let source = "[toc]"
        let toc = tocBlocks(in: source)
        XCTAssertEqual(toc.count, 1)
        XCTAssertEqual(toc[0].kind, .tableOfContents)
        XCTAssertEqual(toc[0].sourceRange, NSRange(location: 0, length: (source as NSString).length))
    }

    func testRecognizesPaddedAndUppercaseToc() {
        let source = "  [TOC]  "
        let toc = tocBlocks(in: source)
        XCTAssertEqual(toc.count, 1)
        XCTAssertEqual(toc[0].kind, .tableOfContents)
    }

    func testRecognizesAzureDoubleBracketToc() {
        for source in ["[[_TOC_]]", "  [[_toc_]]  "] {
            let toc = tocBlocks(in: source)
            XCTAssertEqual(toc.count, 1, "expected \(source) to parse as a TOC directive")
            XCTAssertEqual(toc.first?.kind, .tableOfContents)
        }
    }

    func testTrailingTextIsNotToc() {
        let source = "[toc] extra"
        XCTAssertTrue(tocBlocks(in: source).isEmpty)
        XCTAssertTrue(blocks(in: source).contains { $0.kind == .paragraph })
    }

    func testTocNotAtLineStartIsNotToc() {
        let source = "text [toc]"
        XCTAssertTrue(tocBlocks(in: source).isEmpty)
        XCTAssertTrue(blocks(in: source).contains { $0.kind == .paragraph })
    }

    func testTocWithinDocumentPreservesHeadings() {
        let source = "# H1\n\n[toc]\n\n## H2"
        let document = MarkdownParser().parse(source)
        let toc = document.blocks.filter { $0.kind == .tableOfContents }
        XCTAssertEqual(toc.count, 1)

        let headingLevels: [Int] = document.blocks.compactMap { block in
            if case .heading(let level) = block.kind { return level }
            return nil
        }.sorted()
        XCTAssertEqual(headingLevels, [1, 2])
    }

    func testTocDoesNotProduceLinkSpan() {
        let document = MarkdownParser().parse("[toc]")
        XCTAssertTrue(document.spans.isEmpty)
    }
}
