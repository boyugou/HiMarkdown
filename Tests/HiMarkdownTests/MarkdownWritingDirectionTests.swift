import AppKit
@testable import HiMarkdown
import MarkdownCore
@testable import MarkdownRender
import XCTest

final class MarkdownWritingDirectionTests: XCTestCase {
    private let hello = "\u{645}\u{631}\u{62D}\u{628}\u{627}"
    private let shalom = "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"

    private func direction(_ text: String) -> MarkdownWritingDirection? {
        MarkdownWritingDirection.ofFirstLetter(
            in: text as NSString, range: NSRange(location: 0, length: text.utf16.count)
        )
    }

    /// The style of the first character of each line.
    private func styles(_ source: String, isRightToLeftInterface: Bool = false) -> [NSParagraphStyle] {
        let settings = EditorRenderSettings(
            bodyFontSize: 17, lineHeightMultiple: 1.2, isRightToLeftInterface: isRightToLeftInterface
        )
        let rendered = MarkdownAttributeRenderer(settings: settings).render(source, width: 600)
        var result: [NSParagraphStyle] = []
        var start = 0
        while start < rendered.length {
            result.append(
                rendered.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle ?? .default
            )
            start = NSMaxRange((source as NSString).paragraphRange(for: NSRange(location: start, length: 0)))
        }
        return result
    }

    private func directions(_ source: String, isRightToLeftInterface: Bool = false) -> [NSWritingDirection] {
        styles(source, isRightToLeftInterface: isRightToLeftInterface).map(\.baseWritingDirection)
    }

    func testTheFirstLetterDecides() {
        XCTAssertEqual(direction("\(hello) and English"), .rightToLeft)
        XCTAssertEqual(direction("English and \(hello)"), .leftToRight)
        XCTAssertEqual(direction("12. (\(shalom))"), .rightToLeft)
        XCTAssertEqual(direction("\u{4F60} \(hello)"), .leftToRight)
        XCTAssertEqual(direction("\u{1F600} \(hello)"), .rightToLeft)
        XCTAssertNil(direction("12 + 34 \u{1F600}"))
    }

    func testMarkupDoesNotDecide() {
        XCTAssertEqual(direction("`code` \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("``a ` b`` \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("$x$ \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("<b>\(hello)</b>"), .rightToLeft)
        XCTAssertEqual(direction("[x] \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("[^note] \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("![](a.png) \(hello)"), .rightToLeft)
        XCTAssertEqual(direction("[link](https://x.example) \(hello)"), .leftToRight)
        XCTAssertEqual(direction("5 < 6 `open"), .leftToRight)
    }

    func testEveryTextRunsInItsOwnDirection() {
        let source = "# \(hello)\nEnglish\n\n\(shalom)\nsecond line\n\n- \(hello)\n- item"
        XCTAssertEqual(
            directions(source),
            [.rightToLeft, .natural, .natural, .rightToLeft, .rightToLeft, .natural, .rightToLeft, .natural]
        )
        XCTAssertEqual(styles(source)[0].alignment, .right)
    }

    func testAQuoteHasOneDirection() {
        XCTAssertEqual(directions("> \(hello)\n> English\n> 12"), [.rightToLeft, .rightToLeft, .rightToLeft])
        XCTAssertEqual(directions("> [!NOTE]\n> \(hello)"), [.rightToLeft, .rightToLeft])
    }

    func testCodeStartsAtTheLeftInARightToLeftInterface() {
        let source = "```swift\nlet a = 1\n```\n\nEnglish\n\n\(hello)\n\n    code\n\n> \(hello)\n> ```\n> code\n> ```"
        let all = styles(source, isRightToLeftInterface: true)
        XCTAssertEqual(all[1].baseWritingDirection, .leftToRight)
        XCTAssertEqual(all[1].alignment, .left)
        XCTAssertEqual(all[4].baseWritingDirection, .leftToRight)
        XCTAssertEqual(all[6].baseWritingDirection, .rightToLeft)
        XCTAssertEqual(all[8].baseWritingDirection, .leftToRight)
        XCTAssertEqual(all[10].baseWritingDirection, .rightToLeft)
        XCTAssertEqual(all[12].baseWritingDirection, .leftToRight)
    }

    func testLeftToRightDocumentsKeepTheirStyles() {
        XCTAssertEqual(Set(directions("# Title\n\nText\n\n- item\n\n> quote\n\n```\ncode\n```")), [.natural])
    }

    func testSourceStartsAtTheLeft() {
        let settings = EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 1.2, isRightToLeftInterface: true)
        let source = MarkdownAttributeRenderer(settings: settings).renderPlain("\(hello)\n", width: 600)
        let style = source.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(style?.baseWritingDirection, .leftToRight)
        XCTAssertEqual(style?.alignment, .left)
    }
}
