import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// extended autolink trailing-punctuation rules — the cases hand-written parsers
/// often get wrong. These lock in the verified-correct behavior.
final class MarkdownAutolinkPunctuationTests: XCTestCase {
    private func href(_ source: String) -> String? {
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        guard let open = html.range(of: "href=\""),
              let close = html.range(of: "\"", range: open.upperBound..<html.endIndex) else { return nil }
        return String(html[open.upperBound..<close.lowerBound])
    }

    func testTrailingPeriodExcluded() {
        XCTAssertEqual(href("see https://example.com."), "https://example.com")
    }

    func testTrailingCommaExcluded() {
        XCTAssertEqual(href("https://example.com/path,"), "https://example.com/path")
    }

    func testTrailingExclamationExcludedFromWWW() {
        XCTAssertEqual(href("go to www.example.com!"), "http://www.example.com")
    }

    func testUnbalancedClosingParenExcluded() {
        XCTAssertEqual(href("ref https://example.com/a) here"), "https://example.com/a")
    }

    func testWrappingParensExcluded() {
        XCTAssertEqual(href("(https://example.com)"), "https://example.com")
    }

    func testBalancedParensKept() {
        // Markdown: a trailing ")" is part of the link when matched by a "(" inside it.
        XCTAssertEqual(
            href("https://en.wikipedia.org/wiki/Foo_(bar)"),
            "https://en.wikipedia.org/wiki/Foo_(bar)"
        )
    }

    func testTrailingPeriodExcludedFromEmail() {
        XCTAssertEqual(href("mail a@b.com."), "mailto:a@b.com")
    }

    func testTrailingEmphasisMarkersExcluded() {
        // `*`, `_`, `~` adjacent to a bare URL are emphasis/strikethrough markers.
        XCTAssertEqual(href("*see https://example.com*"), "https://example.com")
        XCTAssertEqual(href("emphasis _https://example.com_"), "https://example.com")
        XCTAssertEqual(href("~~https://example.com~~"), "https://example.com")
    }

    func testInternalUnderscorePreserved() {
        XCTAssertEqual(href("see https://example.com/foo_bar here"), "https://example.com/foo_bar")
    }

    /// Chinese, Japanese and Korean have no space beside an address, and end a clause with fullwidth marks.
    func testAddressesInsideUnspacedText() {
        for (source, expected) in [
            ("请访问https://example.com/a，然后继续", "https://example.com/a"),
            ("（见https://example.com/a）", "https://example.com/a"),
            ("“https://example.com/a”", "https://example.com/a"),
            ("**https://example.com/a**。", "https://example.com/a"),
            ("詳細はwww.example.com、または", "http://www.example.com"),
            ("联系me@example.com获取", "mailto:me@example.com"),
            ("메일은 me@example.com로", "mailto:me@example.com"),
            ("https://zh.wikipedia.org/wiki/中文", "https://zh.wikipedia.org/wiki/中文")
        ] {
            XCTAssertEqual(href(source), expected, source)
        }
        XCTAssertNil(href("xhttps://example.com"))
    }
}
