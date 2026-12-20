import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Adversarial inputs must never crash the parser or renderer, must finish
/// quickly, and must preserve the source-fidelity invariant: the rendered
/// attributed string's characters always equal the original source. These
/// guard product-grade reliability against malformed and pathological Markdown.
final class MarkdownParserRobustnessTests: XCTestCase {
    private let parser = MarkdownParser()

    /// Parses, renders, and asserts the rendered string equals the source.
    private func assertSurvives(_ source: String, file: StaticString = #filePath, line: UInt = #line) {
        let parsed = parser.parse(source)
        // Ranges must stay within bounds of the source.
        let length = (source as NSString).length
        for block in parsed.blocks {
            XCTAssertLessThanOrEqual(
                block.sourceRange.location + block.sourceRange.length,
                length,
                "block range out of bounds",
                file: file,
                line: line
            )
        }
        for span in parsed.spans {
            XCTAssertLessThanOrEqual(
                span.sourceRange.location + span.sourceRange.length,
                length,
                "span range out of bounds",
                file: file,
                line: line
            )
        }
        let rendered = MarkdownAttributeRenderer().render(source, width: 600)
        XCTAssertEqual(rendered.string, source, "source fidelity broken", file: file, line: line)
    }

    func testUnbalancedDelimiters() {
        for source in [
            "**bold without close",
            "close without open**",
            "*_~`[](){}",
            "***", "___", "~~~", "$$$", "====",
            "[link](", "![img](", "[ref][", "[[wiki",
            "$inline math no close",
            "$$\nblock math no close",
            "> [!NOTE] no body close",
            "| a | b\n| - |",
            ":not a definition with no term above"
        ] {
            assertSurvives(source)
        }
    }

    func testDeeplyNestedMarkup() {
        assertSurvives(String(repeating: "*", count: 2000))
        assertSurvives(String(repeating: "[", count: 1000) + String(repeating: "]", count: 1000))
        assertSurvives(String(repeating: "> ", count: 500) + "deep quote")
        assertSurvives(String(repeating: "#", count: 100) + " heading")
        assertSurvives(String(repeating: "  ", count: 100) + "- deeply indented list")
        assertSurvives(
            "$$" + String(repeating: "\\frac{1}{", count: 200) + "x" + String(repeating: "}", count: 200) +
                "$$"
        )
    }

    func testLongRunsAndLines() {
        assertSurvives(String(repeating: "word ", count: 5000))
        assertSurvives(String(repeating: "`", count: 4000))
        assertSurvives(String(repeating: "\n", count: 4000))
        assertSurvives(String(repeating: "a", count: 100_000))
    }

    func testDenseBackslashRunsParseQuickly() {
        let source = String(repeating: "\\", count: 25_000)
        let start = Date()
        _ = parser.parse(source)
        let elapsed = -start.timeIntervalSinceNow
        XCTAssertLessThan(elapsed, 1.0, "dense escape parsing regressed to repeated backward scans (\(elapsed)s)")
    }

    func testMixedUnicodeAndEmoji() {
        assertSurvives("**粗体** _斜体_ `代码` 🎉 ∑∫√ \u{200B}\u{FEFF} \u{0301}combining")
        assertSurvives("# 标题 :smile: [[页面|标签]] #标签 $\\alpha$")
        assertSurvives("\u{1F600}\u{1F1FA}\u{1F1F8} flag and emoji in **bold**")
        assertSurvives("right-to-left \u{05D0}\u{05D1}\u{05D2} **bold** mixed")
    }

    func testMalformedTablesAndMath() {
        assertSurvives("| | | |\n|-|-|-|\n| | |")
        assertSurvives("|\n|\n|")
        assertSurvives("$$\n\\begin{matrix} & & \\\\ & \\end{matrix}\n$$")
        assertSurvives("$x^{^{^{^{2}}}}$")
        assertSurvives("$_{_{_{_{}}}}$")
        assertSurvives("$$\n\\\\\\\\\\\\\n$$")
    }

    func testCarriageReturnsAndTabs() {
        assertSurvives("line1\r\nline2\rline3\n\tindented\r\n")
        assertSurvives("# heading\r\n- item\r\n\t- nested\r\n")
        assertSurvives("\r\n\r\n\r\n")
    }

    func testRawHTMLAndInlineHTMLTagsPreserveSource() {
        // Constructs added in this session must round-trip through parse +
        // render without corrupting the text storage.
        assertSurvives("<details>\n<summary>x</summary>\nbody\n</details>")
        assertSurvives("<div class=\"note\">\nText\n</div>\n\nAfter")
        assertSurvives("Press <kbd>Cmd</kbd>+S and <mark>hi</mark>")
        assertSurvives("H<sub>2</sub>O and x<sup>2</sup>")
        assertSurvives("<table>\n<tr><td>1</td></tr>\n</table>")
    }

    func testEmptyAndWhitespaceOnly() {
        assertSurvives("")
        assertSurvives(" ")
        assertSurvives("   \n   \n   ")
        assertSurvives("\t\t\t")
    }
}
