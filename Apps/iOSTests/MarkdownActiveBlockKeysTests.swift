import XCTest
@testable import HiMarkdowniOS

/// Verifies the block-format detection that drives the keyboard toolbar's
/// active-state highlight: the caret's line is mapped to the right format key
/// (and a task item reads as a task, not a plain bullet).
@MainActor
final class MarkdownActiveBlockKeysTests: XCTestCase {
    private func keys(_ source: String, caretInLineContaining substring: String) -> Set<String> {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        let location = (source as NSString).range(of: substring).location
        controller.textView.selectedRange = NSRange(location: location, length: 0)
        return controller.activeBlockKeys()
    }

    func testHeadingLine() {
        XCTAssertEqual(keys("## Title\n\nbody", caretInLineContaining: "Title"), ["heading"])
    }

    func testBulletLine() {
        XCTAssertEqual(keys("- item\n", caretInLineContaining: "item"), ["bullet"])
    }

    func testNumberedLine() {
        XCTAssertEqual(keys("1. item\n", caretInLineContaining: "item"), ["numbered"])
    }

    func testTaskLineReadsAsTaskNotBullet() {
        XCTAssertEqual(keys("- [x] done\n", caretInLineContaining: "done"), ["task"])
    }

    func testQuoteLine() {
        XCTAssertEqual(keys("> quoted\n", caretInLineContaining: "quoted"), ["quote"])
    }

    func testPlainParagraphHasNoActiveBlock() {
        XCTAssertEqual(keys("just text\n", caretInLineContaining: "text"), [])
    }

    // MARK: - Inline active state

    private func inlineKeys(_ source: String, caretInLineContaining substring: String) -> Set<String> {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        let location = (source as NSString).range(of: substring).location
        controller.textView.selectedRange = NSRange(location: location, length: 0)
        return controller.activeInlineKeys()
    }

    func testCaretInBoldIsActive() {
        XCTAssertEqual(inlineKeys("a **bold** b", caretInLineContaining: "bold"), ["bold"])
    }

    func testCaretInItalicIsActive() {
        XCTAssertEqual(inlineKeys("a *italic* b", caretInLineContaining: "italic"), ["italic"])
    }

    func testCaretInInlineCodeIsActive() {
        XCTAssertEqual(inlineKeys("a `coded` b", caretInLineContaining: "coded"), ["code"])
    }

    func testCaretInStrikethroughIsActive() {
        XCTAssertEqual(inlineKeys("a ~~gone~~ b", caretInLineContaining: "gone"), ["strike"])
    }

    func testCaretInNestedItalicInsideBoldMarksBoth() {
        // The inner emphasis is recovered via nestedEmphasisSpans, so both apply.
        XCTAssertEqual(inlineKeys("**bold _and italic_**", caretInLineContaining: "italic"), ["bold", "italic"])
    }

    func testCaretInPlainTextHasNoInlineStyle() {
        XCTAssertEqual(inlineKeys("just plain words", caretInLineContaining: "plain"), [])
    }
}
