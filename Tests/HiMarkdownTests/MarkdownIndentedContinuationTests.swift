import MarkdownCore
import XCTest
@testable import MarkdownRender

/// An indented code block cannot interrupt a paragraph: a line indented four
/// or more columns directly under paragraph text (or a list item's text) is a
/// continuation of that text, not code. A blank line, a heading, or a thematic
/// break above it makes it code again.
final class MarkdownIndentedContinuationTests: XCTestCase {
    private func kinds(_ source: String) -> [MarkdownBlock.Kind] {
        MarkdownParser().parse(source).blocks
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
            .map(\.kind)
    }

    func testIndentedLineUnderParagraphContinuesTheParagraph() {
        XCTAssertEqual(kinds("foo\n    bar\n"), [.paragraph, .paragraph])
    }

    func testTabIndentedLineUnderParagraphContinuesTheParagraph() {
        XCTAssertEqual(kinds("foo\n\tbar\n"), [.paragraph, .paragraph])
    }

    func testEveryIndentedLineInAChainContinuesTheParagraph() {
        XCTAssertEqual(kinds("foo\n    bar\n        baz\n"), [.paragraph, .paragraph, .paragraph])
    }

    func testIndentedLineUnderUnorderedItemContinuesTheItem() {
        XCTAssertEqual(kinds("- foo\n    bar\n"), [.unorderedListItem, .paragraph])
    }

    func testIndentedLineUnderOrderedItemContinuesTheItem() {
        XCTAssertEqual(kinds("1. foo\n    bar\n"), [.orderedListItem, .paragraph])
    }

    func testIndentedLineAfterBlankLineIsStillCode() {
        XCTAssertEqual(kinds("foo\n\n    bar\n"), [.paragraph, .blank, .indentedCodeBlock])
    }

    func testIndentedLineAfterHeadingIsStillCode() {
        XCTAssertEqual(kinds("# Head\n    code\n"), [.heading(level: 1), .indentedCodeBlock])
    }

    func testIndentedLineAfterThematicBreakIsStillCode() {
        XCTAssertEqual(kinds("***\n    code\n"), [.thematicBreak, .indentedCodeBlock])
    }

    func testContinuationLineIsNotStyledAsACodePanel() {
        let renderer = MarkdownAttributeRenderer()
        func codePanelRuns(_ source: String) -> Int {
            let rendered = renderer.render(
                source, width: 600, activeRanges: [NSRange(location: 0, length: 0)], imageBaseURL: nil
            )
            var runs = 0
            rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: NSRange(
                location: 0,
                length: rendered.length
            )) { value, _, _ in
                if value != nil { runs += 1 }
            }
            return runs
        }

        XCTAssertEqual(codePanelRuns("foo\n    bar\n"), 0)
        XCTAssertEqual(codePanelRuns("- foo\n    bar\n"), 0)
        XCTAssertEqual(codePanelRuns("foo\n\n    bar\n"), 1)
    }

    func testInlineMarkupInAContinuationLineIsParsed() {
        let spans = MarkdownParser().parse("foo\n    **bar**\n").spans
        XCTAssertTrue(spans.contains { span in
            if case .strong = span.kind { return true }
            return false
        })
    }
}
