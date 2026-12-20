import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// CommonMark inline edge cases that hand-written parsers commonly get wrong.
/// These lock in the verified-correct behavior (emphasis flanking/intraword
/// rules, variable-length code spans, link-destination parsing, escapes).
final class MarkdownInlineConformanceTests: XCTestCase {
    private func html(_ source: String) -> String {
        MarkdownHTMLExporter.htmlBody(from: source)
    }

    func testIntrawordUnderscoreDoesNotEmphasize() {
        XCTAssertEqual(html("a_b_c"), "<p>a_b_c</p>")
        XCTAssertEqual(html("foo_bar_baz"), "<p>foo_bar_baz</p>")
    }

    func testIntrawordAsteriskEmphasizes() {
        XCTAssertEqual(html("a*b*c"), "<p>a<em>b</em>c</p>")
        XCTAssertEqual(html("5*6*7"), "<p>5<em>6</em>7</p>")
    }

    func testCodeSpanWinsOverEmphasisDelimiterInsideIt() {
        // A `*` inside a code span is not an emphasis delimiter (code binds
        // tighter). The code span must survive intact rather than being broken
        // by an emphasis span that paired a delimiter sitting inside it.
        let out = html("*a `b* c` d*")
        XCTAssertTrue(
            out.contains("<code spellcheck=\"false\">b* c</code>"),
            "code span should survive the interior asterisk; got \(out)"
        )
        XCTAssertEqual(out, "<p><em>a <code spellcheck=\"false\">b* c</code> d</em></p>")
    }

    func testCodeSpanNestedInsideStrongSurvives() {
        // `**a `b` c**` — the code span sits fully inside the strong span. It is a
        // leaf that binds tighter than emphasis and has no nested re-application
        // channel, so the containment dedup must not drop it (else the code would
        // render as plain bold text). Both spans must be present.
        let doc = MarkdownParser().parse("**a `b` c**")
        XCTAssertTrue(
            doc.spans.contains { if case .strong = $0.kind { return true }; return false },
            "strong span present"
        )
        XCTAssertTrue(
            doc.spans.contains { if case .code = $0.kind { return true }; return false },
            "nested code span preserved"
        )

        // End-to-end: HTML nests <code> inside <strong>.
        let out = html("**a `b` c**")
        XCTAssertTrue(out.contains("<strong>"), "strong rendered; got \(out)")
        XCTAssertTrue(out.contains("<code"), "nested code rendered; got \(out)")
    }

    func testVariableLengthCodeSpans() {
        // A double-backtick span can contain single backticks.
        XCTAssertEqual(html("`` `code` ``"), "<p><code spellcheck=\"false\">`code`</code></p>")
        // A single-backtick opener closes on the next single-backtick run.
        XCTAssertEqual(html("`a``b`"), "<p><code spellcheck=\"false\">a``b</code></p>")
    }

    func testLinkDestinationParsing() {
        XCTAssertEqual(html("[a](b(c))"), #"<p><a href="b(c)">a</a></p>"#)      // balanced parens
        XCTAssertEqual(html("[a](<b c>)"), #"<p><a href="b c">a</a></p>"#)      // angle-bracket dest with space
    }

    func testEscapesProduceLiterals() {
        XCTAssertEqual(html(#"\*not emph\*"#), "<p>*not emph*</p>")
    }

    func testEmphasisNestingAndFlanking() {
        XCTAssertEqual(html("**a*b***"), "<p><strong>a<em>b</em></strong></p>")
        XCTAssertEqual(html("***bold italic***"), "<p><em><strong>bold italic</strong></em></p>")
        // Spaces inside the delimiters defeat the run (not strong).
        XCTAssertEqual(html("** not strong **"), "<p>** not strong **</p>")
    }

    func testAutolinkTextIsLiteralNotMarkdown() {
        // CommonMark 6.5: an angle-bracket autolink's text is the literal URI —
        // `*`/`_`/`~~` inside it must not become emphasis/strikethrough. (http(s)
        // happened to be masked by the bare-URL pass; other schemes were not.)
        XCTAssertEqual(
            html("<ftp://example.com/a*b*c>"),
            #"<p><a href="ftp://example.com/a*b*c">ftp://example.com/a*b*c</a></p>"#
        )
        XCTAssertEqual(
            html("<ftp://example.com/_foo_>"),
            #"<p><a href="ftp://example.com/_foo_">ftp://example.com/_foo_</a></p>"#
        )
        XCTAssertEqual(
            html("<irc://chat/x~~y~~z>"),
            #"<p><a href="irc://chat/x~~y~~z">irc://chat/x~~y~~z</a></p>"#
        )
    }
}
