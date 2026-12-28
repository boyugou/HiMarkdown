import AppKit
import MarkdownExport
import XCTest
@testable import HiMarkdown

/// Every piece of a document reaches the export, in its place, in each format.
final class MarkdownExportCompletenessTests: XCTestCase {
    func testTextBehindACommentIsKept() throws {
        XCTAssertEqual(html("<!-- note --> *text*"), "<p><em>text</em></p>")
        XCTAssertEqual(html("Above\n<!-- a\nb --> below"), "<p>Above</p>\n<p>below</p>")
        try assertTextOfRTFAndWord("<!-- note --> text", contains: ["text"], lacks: ["note"])
    }

    func testALineThatOnlyLooksLikeADefinitionIsText() throws {
        XCTAssertEqual(html(#"[foo]: /url "title" ok"#), #"<p>[foo]: /url "title" ok</p>"#)
        XCTAssertEqual(html("Foo\n[bar]: /baz\n\n[bar]"), "<p>Foo\n[bar]: /baz</p>\n<p>[bar]</p>")
        try assertTextOfRTFAndWord("Foo\n[bar]: /baz", contains: ["Foo", "[bar]: /baz"])
    }

    func testADefinitionCanTakeSeveralLines() {
        for definition in ["[a]:\n/u\n't'", "[a]: /u\n  't'", "[a]:\n   /u 't'"] {
            XCTAssertEqual(html("[a]\n\n" + definition), #"<p><a href="/u" title="t">a</a></p>"#, definition)
        }
        XCTAssertEqual(html("[a]\n\n[a]: /u\nText"), #"<p><a href="/u">a</a></p>"# + "\n<p>Text</p>")
    }

    func testCodeStandsInItsListItem() throws {
        XCTAssertEqual(
            html("1. ```js\n   a\n   ```\n2. b"),
            "<ol><li><pre spellcheck=\"false\"><code class=\"language-js\">a</code></pre></li><li>b</li></ol>"
        )
        // Without its end, code ends with the item.
        XCTAssertEqual(
            html("- ```\n  a\n- b\n\nc"),
            "<ul><li><pre spellcheck=\"false\"><code>a</code></pre></li><li>b</li></ul>\n<p>c</p>"
        )
        XCTAssertTrue(
            html("10. a\n\n        code\n")
                .contains("<pre spellcheck=\"false\"><code>code</code></pre></li>")
        )
        try assertTextOfRTFAndWord("- ```\n  let a\n  ```\n- b", contains: ["let a", "b"], lacks: ["```"])
    }

    func testIndentedCodeMayLookLikeAList() {
        XCTAssertEqual(
            html("    <a/>\n    *hi*\n\n    - one"),
            "<pre spellcheck=\"false\"><code>&lt;a/&gt;\n*hi*\n\n- one</code></pre>"
        )
    }

    func testCodeLosesTheIndentationOfItsFence() {
        XCTAssertEqual(
            html("  ```\naaa\n  aaa\n    aaa\n  ```"),
            "<pre spellcheck=\"false\"><code>aaa\naaa\n  aaa</code></pre>"
        )
    }

    func testTextBelowTheEndOfAQuoteIsNotPartOfIt() throws {
        for end in [">", "> ", "> # H", "> ---", "> ```\n> c\n> ```", "> | a |\n> | - |"] {
            let result = html("> a\n>\n" + end + "\nbelow")
            XCTAssertTrue(result.hasSuffix("</blockquote>\n<p>below</p>"), result)
        }
        // Text can go on without a `>`.
        XCTAssertEqual(html("> a\nb\n> c"), "<blockquote><p>a\nb\nc</p></blockquote>")
        XCTAssertFalse(try rtf("> a\nb").contains("\\par\n\\pard\\sa120 b"))
        XCTAssertTrue(try rtf("> a\n>\nb").contains("\\pard\\sa120 b\\par"))
    }

    func testIndentedCodeInAQuoteIsCode() {
        XCTAssertEqual(
            html("> Text\n>\n>     let *a*\n>\n>       b\n>\n> More"),
            "<blockquote><p>Text</p>\n<pre spellcheck=\"false\"><code>let *a*\n\n  b</code></pre>\n<p>More</p></blockquote>"
        )
        // It goes on with a text, or belongs to a list item.
        XCTAssertEqual(html("> Text\n>     more"), "<blockquote><p>Text\n    more</p></blockquote>")
        XCTAssertFalse(html("> 1. a\n>\n>     b").contains("<code>"))
        let document = word("> Text\n>\n>     let *a*\n>\n> ```\n> *b*\n> ```")
        XCTAssertTrue(document.contains(">let *a*<") && document.contains(">*b*<"), document)
        XCTAssertFalse(document.contains("```"))
        let callout = word("> [!NOTE]\n> *a*\n>\n>     let *a*\n>\n> ```\n> *b*\n> ```\n\nText")
        XCTAssertTrue(callout.contains(">let *a*<") && callout.contains(">*b*<") && callout.contains(">a<"), callout)
        XCTAssertFalse(callout.contains("```"))
        XCTAssertTrue(word("> [!NOTE]\n>     *a*").contains(">a<"))
        // A line without a marker goes on with the quote and holds no code.
        XCTAssertTrue(word("> a\nb\n    *c*").contains(">c<"))
    }

    func testALineBreakNeedsTextBelowIt() throws {
        XCTAssertEqual(html("a  \nb  \n\n# c  \n"), "<p>a<br>\nb</p>\n<h1 id=\"c\">c</h1>")
        XCTAssertEqual(html("*a  \nb*"), "<p><em>a<br>\nb</em></p>")
        XCTAssertEqual(html("a\\\nb"), "<p>a<br>\nb</p>")
        XCTAssertEqual(html("<br>"), "<p><br></p>")
        // Word showed an empty line in the middle, and both one at the end.
        XCTAssertEqual(word("a  \nb  \n").components(separatedBy: "<w:br/>").count, 2)
        XCTAssertEqual(try rtf("a  \nb<br>\nc  \n").components(separatedBy: "\\line ").count, 3)
    }

    func testABackslashAtTheEndOfATextIsShown() {
        XCTAssertEqual(html("C:\\Users\\"), "<p>C:\\Users\\</p>")
        for source in [
            "Text\\\n", "Text\\\n\nMore", "Text\\\n- More", "- Text\\\n- More", "> Text\\\n\nMore",
            "Text\\\n```\nMore\n```",
            "# Text\\\nMore", "Text\\\n===\nMore"
        ] {
            XCTAssertTrue(html(source).contains("Text\\<"), html(source))
        }
        XCTAssertEqual(html("- a\\\n  b"), "<ul><li>a<br>\nb</li></ul>")
    }

    func testTheAlternativeTextOfAPictureHasNoMarkup() throws {
        XCTAssertEqual(
            html("![a **b** ![c](/d) `e` \\*](/u)"), #"<p><img src="/u" alt="a b c e *"></p>"#
        )
        XCTAssertTrue(try rtf("![a **b**](/u)").contains("a b"))
        XCTAssertTrue(word("![a **b**](/u)").contains("a b"))
        let source = "![a **b**](/u)"
        let spoken = MarkdownAccessibleSpokenText.substitutions(
            in: MarkdownParser().parse(source), source: source as NSString,
            containedIn: NSRange(location: 0, length: source.utf16.count),
            labels: .init(
                emptyImagePlaceholder: nil, codeBlock: "", languageCodeBlockFormat: "%@", mermaidDiagramPlaceholder: "",
                mathFormula: "", tableSummaryFormat: "", tableRowFormat: "", tableEmptyCell: "", footnoteFormat: ""
            )
        )
        XCTAssertEqual(spoken.map(\.spokenText), ["a b"])
    }

    func testAnEscapedExclamationMarkStandsBeforeALink() {
        XCTAssertEqual(html("\\![a](/u)"), #"<p>!<a href="/u">a</a></p>"#)
    }

    func testFormatsGoAcrossTheLinesOfAnUnderlinedHeading() {
        XCTAssertEqual(
            html("A *b\nc* `d`\n==="),
            "<h1 id=\"a-bc-d\">A <em>b\nc</em> <code spellcheck=\"false\">d</code></h1>"
        )
    }

    func testAHeadingBehindAListMarkerIsAHeading() throws {
        XCTAssertEqual(
            html("- # Foo *a*\n  text\n- ## Bar ##"),
            "<ul><li><h1>Foo <em>a</em></h1>text</li><li><h2>Bar</h2></li></ul>"
        )
        XCTAssertEqual(html("1. ### A\n\n   text"), "<ol><li><h3>A</h3><p>text</p></li></ol>")
        XCTAssertEqual(html("> - # A"), "<blockquote><ul><li><h1>A</h1></li></ul></blockquote>")
        // A heading has one line, so a backslash at its end breaks nothing.
        XCTAssertEqual(html("- # A\\\n  text"), "<ul><li><h1>A\\</h1>text</li></ul>")
        for source in ["- #tag", "- #", "- # ", "- [ ] # A"] {
            XCTAssertFalse(html(source).contains("<h1"), source)
        }
        let document = word("- # Foo\n- bar")
        XCTAssertTrue(document.contains(#"<w:pStyle w:val="Heading1"/><w:numPr>"#), document)
        XCTAssertTrue(document.contains(">Foo<"), document)
        let text = try rtf("- # Foo\n- bar")
        XCTAssertTrue(text.contains(#"\bullet\tab \fs64\b Foo\b0"#), text)
    }

    func testRawHTMLIsKeptInRTF() throws {
        try assertTextOfRTFAndWord("<div align=\"center\">\nHello\n</div>", contains: ["Hello"])
    }

    // MARK: - Helpers

    private func html(_ source: String) -> String {
        MarkdownHTMLExporter.htmlBody(from: source).trimmingCharacters(in: .newlines)
    }

    private func rtf(_ source: String) throws -> String {
        try String(decoding: XCTUnwrap(MarkdownRTFExporter.rtfData(from: source)), as: UTF8.self)
    }

    private func word(_ source: String) -> String {
        MarkdownDOCXExporter.DocumentBuilder(
            parsed: MarkdownParser().parse(source), syntaxOptions: .default, imageBaseURL: nil
        ).buildDocumentXML()
    }

    private func assertTextOfRTFAndWord(
        _ source: String, contains texts: [String], lacks others: [String] = [], line: UInt = #line
    ) throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
        let fromRTF = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil)).string
        let fromWord = word(source).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for result in [fromRTF, fromWord] {
            for text in texts { XCTAssertTrue(result.contains(text), result, line: line) }
            for other in others { XCTAssertFalse(result.contains(other), result, line: line) }
        }
    }
}
