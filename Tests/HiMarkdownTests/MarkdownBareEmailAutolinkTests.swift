import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// Bare email addresses (no angle brackets) autolink with a `mailto:`
/// destination, a common Markdown extension. The pattern is conservative to avoid false
/// positives on mentions, paths, and text inside URLs.
final class MarkdownBareEmailAutolinkTests: XCTestCase {
    func testBareEmailGetsMailtoLink() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Email name@example.com please")
        XCTAssertTrue(html.contains("<a href=\"mailto:name@example.com\">name@example.com</a>"), html)
    }

    func testAngleBracketEmailStillSingleLink() {
        // The angle-bracket form is handled separately; the bare match inside it
        // must not produce a second anchor.
        let html = MarkdownHTMLExporter.htmlBody(from: "<name@example.com>")
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 1, html)
        XCTAssertTrue(html.contains("mailto:name@example.com"), html)
    }

    func testMentionWithoutDomainNotLinked() {
        let html = MarkdownHTMLExporter.htmlBody(from: "ping @user about it")
        XCTAssertFalse(html.contains("mailto:"), html)
    }

    func testEmailInLinkDestinationNotAutolinked() {
        let html = MarkdownHTMLExporter.htmlBody(from: "[mail](me@example.com)")
        XCTAssertTrue(html.contains("<a href=\"me@example.com\">mail</a>"), html)
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 1, html)
    }

    func testTrailingPunctuationExcluded() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Write to a@b.com.")
        XCTAssertTrue(html.contains("mailto:a@b.com\">a@b.com</a>"), html)
        XCTAssertFalse(html.contains("a@b.com.\""), html)
    }

    func testSourceFidelityPreserved() {
        let source = "Contact x@y.org now"
        let rendered = MarkdownAttributeRenderer().render(source, width: 600, activeRanges: [])
        XCTAssertEqual(rendered.string, source)
    }

    func testBareEmailLinksInsidePureProseBlockquote() {
        // The blockquote inner-HTML fast path must not skip the bare-email
        // autolink pass; the same prose links at top level.
        let html = MarkdownHTMLExporter.htmlBody(from: "> Contact me@example.com")
        XCTAssertTrue(html.contains("mailto:me@example.com"), html)
    }
}
