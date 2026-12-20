import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// The source-fidelity invariant: rendering is attributes + overlays *over* the
/// source — the rendered attributed string's characters must always equal the
/// source verbatim, for every input, with no crash. These adversarial inputs
/// stress Unicode, multi-scalar grapheme clusters, control characters, and
/// malformed / unbalanced markup that the parsers must tolerate.
final class MarkdownSourceFidelityFuzzTests: XCTestCase {
    private static let inputs: [String] = [
        "",
        " ",
        "\n\n\n",
        "\t\t",
        "plain prose with no markup at all",
        // CJK and full-width punctuation
        "中文段落，包含**强调**和`代码`以及[链接](http://例子.cn)。",
        "日本語の文章 <ruby>漢<rt>かん</rt></ruby> です。",
        // multi-scalar emoji (ZWJ sequences, skin tones, flags)
        "family 👨‍👩‍👧‍👦 wave 👋🏽 flag 🇯🇵 in :smile: text",
        // combining marks and decomposed forms
        "café e\u{0301}gal n\u{0303} a\u{0300}\u{0301}",
        // RTL
        "mixed العربية and עברית text **bold**",
        // control / zero-width
        "zero\u{200B}width and bidi \u{202E}override\u{202C} here",
        // unbalanced / malformed markup
        "**unclosed strong and *unclosed em and `unclosed code",
        "[unclosed link( and ![unclosed image](",
        "$unclosed math and $$ also unclosed",
        "<u>unclosed and <ruby>partial<rt>",
        "> > > deeply nested quote with no content",
        "- \n  - \n    - empty nested list items",
        String(repeating: "*", count: 200),
        String(repeating: "[", count: 200),
        String(repeating: "> ", count: 100) + "x",
        String(repeating: "#", count: 50) + " heading",
        "\\\\\\\\escaped backslashes\\\\ and \\* escaped star",
        "| a | b |\n|---|\n| c |",  // ragged table
        "term\n: def\n: def2",
        "[^1] footnote ref with no def and [^]: empty",
        "text with \r\n CRLF and \r lone CR endings\r\nmixed",
        "trailing spaces hard break  \nnext line",
        "a very long single line " + String(repeating: "word ", count: 5000),
    ]

    func testRenderPreservesSourceCharactersExactly() {
        let renderer = MarkdownAttributeRenderer()
        for source in Self.inputs {
            let rendered = renderer.render(source, width: 700)
            XCTAssertEqual(
                rendered.string,
                source,
                "render mutated source characters for input: \(source.debugDescription.prefix(80))"
            )
        }
    }

    func testRenderWithCaretActiveStillPreservesSource() {
        // Active ranges reveal markup; the character content must still match.
        let renderer = MarkdownAttributeRenderer()
        for source in Self.inputs where !source.isEmpty {
            let mid = (source as NSString).length / 2
            let rendered = renderer.render(source, width: 700, activeRanges: [NSRange(location: mid, length: 0)])
            XCTAssertEqual(
                rendered.string,
                source,
                "active-range render mutated source for: \(source.debugDescription.prefix(80))"
            )
        }
    }

    func testParseAndHTMLExportDoNotCrashOnAdversarialInput() {
        for source in Self.inputs {
            _ = MarkdownParser().parse(source)
            _ = MarkdownHTMLExporter.htmlBody(from: source)
        }
    }
}
