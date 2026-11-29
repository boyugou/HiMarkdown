import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

/// The "Detect bare URLs and emails" preference gates only *bare* autolink
/// recognition; explicit `<url>` autolinks and `[title](url)` links must keep
/// working when it is off.
final class MarkdownAutolinkToggleTests: XCTestCase {
    private func html(_ source: String, autolinks: Bool) -> String {
        var options = MarkdownSyntaxOptions.default
        options.autolinks = autolinks
        return MarkdownHTMLExporter.htmlBody(from: source, syntaxOptions: options)
    }

    func testBareURLLinkedWhenOnPlainWhenOff() {
        XCTAssertTrue(html("see https://example.com", autolinks: true).contains(#"<a href="https://example.com""#))
        let off = html("see https://example.com", autolinks: false)
        XCTAssertFalse(off.contains("<a href"), off)
    }

    func testBareEmailAndWWWFollowTheToggle() {
        XCTAssertTrue(html("mail a@b.com", autolinks: true).contains("<a href"))
        XCTAssertFalse(html("mail a@b.com", autolinks: false).contains("<a href"))
        XCTAssertTrue(html("go www.example.com", autolinks: true).contains("<a href"))
        XCTAssertFalse(html("go www.example.com", autolinks: false).contains("<a href"))
    }

    func testExplicitLinkFormsStillWorkWhenBareAutolinksOff() {
        XCTAssertTrue(html("<https://example.com>", autolinks: false).contains("<a href"))
        XCTAssertTrue(html("[site](https://example.com)", autolinks: false).contains(#"<a href="https://example.com""#))
    }
}
