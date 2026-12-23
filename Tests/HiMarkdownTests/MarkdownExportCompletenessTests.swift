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
