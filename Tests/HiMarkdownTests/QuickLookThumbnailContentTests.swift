import XCTest
import MarkdownExport

/// The Quick Look thumbnail's title + body-line extraction is pure text
/// processing (heading heuristic, front-matter skip, markup stripping), verified
/// here without any drawing.
final class QuickLookThumbnailContentTests: XCTestCase {
    func testTitleFromHeadingAndFollowingBodyLines() {
        let content = QuickLookThumbnailContent.content(from: "# Title\n\nFirst line.\nSecond line.\n")
        XCTAssertEqual(content.title, "Title")
        XCTAssertEqual(content.bodyLines, ["First line.", "Second line."])
    }

    func testFrontMatterSkipped() {
        let source = "---\ntitle: Ignored\ntags: [a, b]\n---\n# Real Title\n\nBody text.\n"
        let content = QuickLookThumbnailContent.content(from: source)
        XCTAssertEqual(content.title, "Real Title")
        XCTAssertEqual(content.bodyLines, ["Body text."])
    }

    func testNoHeadingUsesFirstProseLineAsTitle() {
        let content = QuickLookThumbnailContent.content(from: "Just some prose.\nA second line.\n")
        XCTAssertEqual(content.title, "Just some prose.")
        XCTAssertEqual(content.bodyLines, ["A second line."])
    }

    func testSetextHeadingUnderlineNotTreatedAsBody() {
        let content = QuickLookThumbnailContent.content(from: "Heading\n=======\n\nBody after.\n")
        XCTAssertEqual(content.title, "Heading")
        XCTAssertEqual(content.bodyLines, ["Body after."])
    }

    func testInlineAndBlockMarkupStrippedFromBody() {
        let source = "# T\n\n- **bold** and _italic_ and `code`\n> a quote line\n[link](https://x.com) tail\n"
        let content = QuickLookThumbnailContent.content(from: source)
        XCTAssertEqual(content.bodyLines[0], "bold and italic and code")
        XCTAssertEqual(content.bodyLines[1], "a quote line")
        XCTAssertEqual(content.bodyLines[2], "link tail")
    }

    func testThematicBreakAndTableSeparatorSkipped() {
        let source = "# T\n\nReal line.\n\n---\n\n| a | b |\n| - | - |\n| 1 | 2 |\n"
        let content = QuickLookThumbnailContent.content(from: source)
        XCTAssertEqual(content.bodyLines.first, "Real line.")
        XCTAssertFalse(content.bodyLines.contains { $0.contains("---") })
        XCTAssertFalse(content.bodyLines.contains { $0.allSatisfy { c in c == "|" || c == "-" || c == " " } })
    }

    func testCodeFenceContentShownFencesHidden() {
        let source = "# T\n\n```swift\nlet x = 1\n```\n"
        let content = QuickLookThumbnailContent.content(from: source)
        XCTAssertTrue(content.bodyLines.contains("let x = 1"))
        XCTAssertFalse(content.bodyLines.contains { $0.contains("```") })
    }

    func testLongLineClippedWithEllipsis() {
        let long = String(repeating: "word ", count: 60)
        let content = QuickLookThumbnailContent.content(from: "# T\n\n\(long)\n", maxBodyLines: 1, maxLineLength: 40)
        XCTAssertEqual(content.bodyLines.count, 1)
        XCTAssertTrue(content.bodyLines[0].hasSuffix("\u{2026}"))
        XCTAssertLessThanOrEqual(content.bodyLines[0].count, 41)
    }

    func testBodyLineCountCappedByMaxBodyLines() {
        let source = "# T\n\n" + (1...20).map { "line \($0)" }.joined(separator: "\n")
        let content = QuickLookThumbnailContent.content(from: source, maxBodyLines: 4)
        XCTAssertEqual(content.bodyLines.count, 4)
    }

    func testEmptyDocumentProducesEmptyContent() {
        let content = QuickLookThumbnailContent.content(from: "")
        XCTAssertTrue(content.title.isEmpty)
        XCTAssertTrue(content.bodyLines.isEmpty)
    }
}
