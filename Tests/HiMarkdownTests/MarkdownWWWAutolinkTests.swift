import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// Bare `www.` URLs (no scheme) autolink as a common Markdown extension, with the link
/// destination prefixed by `http://` while the displayed text stays as written.
final class MarkdownWWWAutolinkTests: XCTestCase {
    func testWWWLinkGetsHTTPDestination() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Visit www.google.com today")
        XCTAssertTrue(html.contains("<a href=\"http://www.google.com\">www.google.com</a>"), html)
    }

    func testTrailingPunctuationExcluded() {
        let html = MarkdownHTMLExporter.htmlBody(from: "(see www.example.com).")
        XCTAssertTrue(html.contains("href=\"http://www.example.com\">www.example.com</a>"), html)
        XCTAssertFalse(html.contains("www.example.com)"), html)
    }

    func testWWWInsideSchemeURLNotDoubleLinked() {
        // The scheme-qualified URL wins; no nested/duplicate anchor for its www.
        let html = MarkdownHTMLExporter.htmlBody(from: "https://www.google.com/path")
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 1, html)
        XCTAssertTrue(html.contains("href=\"https://www.google.com/path\""), html)
    }

    func testWWWInLinkDestinationNotAutolinked() {
        let html = MarkdownHTMLExporter.htmlBody(from: "[site](www.google.com)")
        XCTAssertTrue(html.contains("<a href=\"www.google.com\">site</a>"), html)
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 1, html)
    }

    func testSourceFidelityPreserved() {
        let source = "Go to www.example.org now"
        let rendered = MarkdownAttributeRenderer().render(source, width: 600, activeRanges: [])
        XCTAssertEqual(rendered.string, source)
    }

    func testWWWLinksInsidePureProseBlockquote() {
        // The blockquote inner-HTML fast path must not skip the www autolink pass.
        let html = MarkdownHTMLExporter.htmlBody(from: "> Visit www.example.com")
        XCTAssertTrue(html.contains("http://www.example.com"), html)
    }
}
