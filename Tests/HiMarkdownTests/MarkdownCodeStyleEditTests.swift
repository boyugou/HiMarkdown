import EditorKit
import MarkdownCore
import XCTest

/// Code as a style of the line, and callouts chosen before typing.
final class MarkdownCodeStyleEditTests: XCTestCase {
    /// `¦` marks the caret, or both ends of the selection.
    private func apply(_ marked: String, _ make: (String, NSRange) -> MarkdownBlockEdit?) throws -> String {
        let parts = marked.components(separatedBy: "¦")
        let source = parts.joined()
        let range = NSRange(location: parts[0].utf16.count, length: parts.count == 3 ? parts[1].utf16.count : 0)
        let edit = try XCTUnwrap(make(source, range), marked)
        let changed = NSMutableString(string: source)
        changed.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        if edit.selectedRangeAfterEdit.length > 0 { changed.insert("¦", at: NSMaxRange(edit.selectedRangeAfterEdit)) }
        changed.insert("¦", at: edit.selectedRangeAfterEdit.location)
        return changed as String
    }

    private func codeStyle(_ marked: String) throws -> String {
        try apply(marked) { source, range in
            MarkdownBlockEditor.codeStyleEdit(
                text: source, selectedRange: range,
                sourceOrderedBlocks: MarkdownParser().parse(source).blocks
                    .sorted { $0.sourceRange.location < $1.sourceRange.location }
            )
        }
    }

    func testTheLineBecomesCodeAndLosesItsOtherType() throws {
        XCTAssertEqual(try codeStyle("let a¦ = 1"), "```\nlet a¦ = 1\n```")
        XCTAssertEqual(try codeStyle("# Trail¦ map"), "```\nTrail¦ map\n```")
        XCTAssertEqual(try codeStyle("- item¦"), "```\nitem¦\n```")
        XCTAssertEqual(try codeStyle("> quoted¦"), "> ```\n> quoted¦\n> ```")
        XCTAssertEqual(try codeStyle("a\r\n\r\nb¦\r\n\r\nc"), "a\r\n\r\n```\r\nb¦\r\n```\r\n\r\nc")
    }

    func testTheFencesAreLongerThanThoseInTheCode() throws {
        XCTAssertEqual(try codeStyle("¦a\n```\nb¦"), "````\n¦a\n```\nb¦\n````")
        XCTAssertEqual(try codeStyle("¦> a\n> ````¦"), "> `````\n¦> a\n> ````¦\n> `````")
        XCTAssertEqual(try codeStyle("¦`a` and ``b``¦"), "```\n¦`a` and ``b``¦\n```")
    }

    func testSelectedLinesOfAQuoteStayInIt() throws {
        XCTAssertEqual(try codeStyle("> ¦a\n>\n> b¦\n\nc"), "> ```\n¦> a\n>\n> b¦\n> ```\n\nc")
        XCTAssertEqual(try codeStyle("¦> a\nb¦"), "```\n¦> a\nb¦\n```")
        XCTAssertEqual(try codeStyle("> ```\n> a¦\n> ```"), "> a¦\n")
        XCTAssertEqual(
            try codeStyle("> One\n> ```swift\n> a¦\n> b\n> ```\n> Two\n\nc"), "> One\n>\n> a¦\n> b\n>\n> Two\n\nc"
        )
        XCTAssertEqual(try codeStyle("> [!TIP]\n> Do\n>\n> ```\n> a¦\n> ```"), "> [!TIP]\n> Do\n>\n> a¦\n")
    }

    func testAnEmptyLineStartsAnEmptyBlock() throws {
        XCTAssertEqual(try codeStyle("Intro\n\n¦"), "Intro\n\n```\n¦\n```")
    }

    func testInsideACodeBlockTheFencesGo() throws {
        XCTAssertEqual(try codeStyle("```swift\nlet¦ a\n```"), "let¦ a\n")
        XCTAssertEqual(try codeStyle("Intro\n\n```\nlet¦ a\nlet b\n```\n\nEnd"), "Intro\n\nlet¦ a\nlet b\n\nEnd")
        XCTAssertEqual(try codeStyle("Intro\n```\nlet¦ a\n```\nEnd"), "Intro\n\nlet¦ a\n\nEnd")
        XCTAssertEqual(try codeStyle("```\nunclosed¦"), "unclosed¦")
    }

    func testACalloutStartsEmptyWithTheCaretInside() throws {
        func tip(_ marked: String) throws -> String {
            try apply(marked) { MarkdownBlockEditor.alertEdit(kind: .tip, text: $0, selectedRange: $1) }
        }
        XCTAssertEqual(try tip("Intro\n\n¦"), "Intro\n\n> [!TIP]\n> ¦")
        XCTAssertEqual(try tip("Intro\n¦\nEnd"), "Intro\n\n> [!TIP]\n> ¦\n\nEnd")
        XCTAssertEqual(try tip("wr¦ite"), "> [!TIP]\n> wr¦ite")
    }
}
