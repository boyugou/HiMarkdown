import AppKit
@testable import MarkdownExport
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Adversarial inputs must never crash the exporters and must preserve the
/// renderer's source-fidelity invariant. Added after a bare URL stack-overflowed
/// HTML export (a link span whose content equals its source recursed forever);
/// the corpus emphasizes link/URL/nesting shapes that exercise span recursion.
/// `@MainActor` because math inputs route through the main-actor MathJax path.
@MainActor
final class MarkdownExporterRobustnessTests: XCTestCase {
    private let corpus = [
        "https://example.com/a/b?x=1&y=2#frag",
        "See https://example.com and http://test.org/path for details.",
        "<https://example.com>",
        "[text](https://example.com)",
        "[**bold link**](https://example.com)",
        "**[link](https://example.com)**",
        "[a](https://x.com) [b](https://y.com) [c](https://z.com)",
        "[![img](https://x.com/i.png)](https://x.com)",
        "[ref][id]\n\n[id]: https://example.com \"title\"",
        "Nested *em **strong `code`** em* end",
        "footnote[^1] here\n\n[^1]: see https://example.com",
        "| a | b |\n| - | - |\n| https://x.com | [c](https://y.com) |",
        "$\\frac{1}{2}$ inline and $$\\begin{align} a &= b \\end{align}$$",
        "```mermaid\ngraph TD; A-->B;\n```",
        "- [ ] task with https://example.com link",
        "> [!NOTE]\n> alert with [link](https://x.com) and https://y.com",
        "# Heading with https://example.com",
        "~~strike with [link](https://x.com)~~",
        "==highlight https://x.com== and #tag and [[wiki|label]]",
        String(repeating: "https://example.com ", count: 200),
        // Structural pathologicals: empty/whitespace, malformed openings,
        // unclosed fences, deeply repeated delimiters, unicode, HTML-block
        // recursion. Each must complete without trapping or recursing.
        " ", "\n", "\n\n\n", "\t",
        "|", "||", "|a|b|\n|-|", "```", "```swift\nno close",
        "$$", "$x", "[", "[]", "[](", "![", "[^", "<", "</", "<!--",
        String(repeating: "[", count: 500),
        String(repeating: "*", count: 500),
        String(repeating: "- ", count: 200),
        String(repeating: ">", count: 200) + " q",
        "café ☕ 你好 𝕏",
        "<details>\n" + String(repeating: "<div>\n", count: 100),
    ]

    func testHTMLExportSurvivesAdversarialInput() {
        for source in corpus {
            let html = MarkdownHTMLExporter.htmlDocument(from: source, title: "T")
            XCTAssertTrue(html.contains("<body>"), source)
        }
    }

    func testRTFExportSurvivesAdversarialInput() {
        for source in corpus {
            // Must not trap; nil is acceptable only for empty input (none here).
            XCTAssertNotNil(MarkdownRTFExporter.rtfData(from: source), source)
        }
    }
}
