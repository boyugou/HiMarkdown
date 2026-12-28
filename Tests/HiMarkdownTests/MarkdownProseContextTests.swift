import EditorKit
import MarkdownCore
import XCTest

/// The phone keyboard may correct and capitalize only what a person writes as language.
final class MarkdownProseContextTests: XCTestCase {
    /// `¦` marks the caret.
    private func isProse(_ marked: String) throws -> Bool {
        let caret = (marked as NSString).range(of: "¦").location
        XCTAssertNotEqual(caret, NSNotFound)
        let source = marked.replacingOccurrences(of: "¦", with: "")
        let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(MarkdownParser().parse(source).blocks)
        return MarkdownProseContext.isProse(at: caret, source: source as NSString, sourceOrderedBlocks: blocks)
    }

    func testWritingIsProse() throws {
        for marked in [
            "¦", "Hello wor¦ld", "# Title¦", "- item¦", "- [ ] task¦", "> quoted¦", "> [!NOTE]\n> A word¦",
            "**bold¦**", "*it¦*", "~~old¦~~", "==mark¦==", "<u>under¦</u>", "H<sub>2¦</sub>",
            "| A | B |\n| --- | --- |\n| one¦ | two |", "[^1]: A note¦", "Text\n\n¦",
            "```\ncode\n```\n¦", "```\ncode\n```\n\nAfter¦", "---\ntitle: x\n---\n\nBody¦", "Above\n\n---\nBelow¦"
        ] {
            XCTAssertTrue(try isProse(marked), marked.debugDescription)
        }
    }

    func testLiteralBlocksAreNot() throws {
        for marked in [
            "```swift\nlet x¦\n```", "```sw¦ift\nlet x\n```", "```\nno closing fence¦", "```\nfirst\n¦",
            "    indented¦",
            "> ```\n> quoted¦\n> ```", "$$\nx^2¦\n$$", "---\ntitle: my¦\n---\n\nBody", "---\ntitle: still ope¦",
            "<div>\nraw¦\n</div>", "<!-- draft¦ -->", "[home]: https://example¦.com", "| A | B |\n| --¦- | --- |"
        ] {
            XCTAssertFalse(try isProse(marked), marked.debugDescription)
        }
    }

    func testInlineLiteralsAreNotEvenBeforeTheyAreClosed() throws {
        for marked in [
            "Run `make¦` now", "Run `make¦", "Run `¦`", "``a ` b¦``", "Say $x + y¦$", "Say $x +¦", "Say $$x¦",
            "[site](https://exa¦mple.com)", "[site](¦)", "[site](exa¦", "[site](a \"ti¦tle\")", "[site][hom¦e]",
            "![photo](pic¦.png)", "<https://exa¦", "<span cla¦ss=\"x\">", "<span cla¦", "</sp¦an>", "<kbd>Cm¦d</kbd>",
            "[[Other no¦te]]", "[[¦]]", "Text[^no¦te]", "> [!NO¦TE]", "a <!-- hid¦den --> b"
        ] {
            XCTAssertFalse(try isProse(marked), marked.debugDescription)
        }
    }

    func testSymbolsAreNotWhileTheyAreTyped() throws {
        for marked in ["See #proj¦", "https://exa¦", "at www.exa¦", ":smi¦", "\\alp¦", "(#tag¦"] {
            XCTAssertFalse(try isProse(marked), marked.debugDescription)
        }
    }

    func testHelpReturnsAfterTheClosingDelimiter() throws {
        for marked in [
            "Run `make`¦", "Run `make` no¦w", "Say $x$ and¦", "It costs $5 and¦", "5 < 6 and¦", "a \\` b¦", "a \\$x b¦",
            "[site¦](https://example.com)", "[site](https://example.com) no¦w", "![a ph¦oto](pic.png)",
            "[![al¦t](pic.png)](https://example.com)", "<span class=\"x\">wo¦rd</span>", "<kbd>Cmd</kbd> is¦",
            "[[Note]] and¦", "Text[^1] and¦", "See #project no¦w", "A #tag, no¦w", ":smile: an¦d", "[a](b(c)d) an¦d"
        ] {
            XCTAssertTrue(try isProse(marked), marked.debugDescription)
        }
    }

    func testASentenceStartsBehindAMarkerUntilTheFirstWordEnds() {
        func starts(_ marked: String) -> Bool {
            let caret = (marked as NSString).range(of: "¦").location
            let source = marked.replacingOccurrences(of: "¦", with: "")
            return MarkdownProseContext.startsMarkedText(at: caret, in: source as NSString)
        }
        for marked in ["- ¦", "Intro\n\n- [ ] ¦", "2. fir¦st", "## Tit¦le", "> ¦", "> - quo¦"] {
            XCTAssertTrue(starts(marked), marked.debugDescription)
        }
        for marked in ["¦", "wor¦d", "- one ¦", "- one tw¦o", "-¦ one", "## A tit¦le", "- one\n\nnex¦t"] {
            XCTAssertFalse(starts(marked), marked.debugDescription)
        }
    }
}
