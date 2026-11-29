import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinkTitleTests: XCTestCase {
    func testInlineLinkWithDoubleQuotedTitle() {
        let document = MarkdownParser().parse(#"[x](http://e.com "Hi")"#)
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: "Hi")])
    }

    func testInlineLinkWithoutTitle() {
        let document = MarkdownParser().parse("[x](http://e.com)")
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: nil)])
    }

    func testInlineLinkWithSingleQuotedTitle() {
        let document = MarkdownParser().parse("[x](http://e.com 'Hi')")
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: "Hi")])
    }

    func testInlineLinkWithParenthesizedTitle() {
        let document = MarkdownParser().parse("[x](http://e.com (Hi))")
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: "Hi")])
    }

    func testTitleWithSpacesParsesFully() {
        let document = MarkdownParser().parse(#"[x](http://e.com "Hello there friend")"#)
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: "Hello there friend")])
    }

    func testInlineImageWithTitle() {
        let document = MarkdownParser().parse(#"![a](img.png "Cap")"#)
        XCTAssertEqual(document.spans.map(\.kind), [.image(altText: "a", destination: "img.png", title: "Cap")])
    }

    func testImageWithSingleQuotedTitle() {
        let document = MarkdownParser().parse("![a](img.png 'Cap')")
        XCTAssertEqual(document.spans.map(\.kind), [.image(altText: "a", destination: "img.png", title: "Cap")])
    }

    func testAngleBracketDestinationWithTitle() {
        let document = MarkdownParser().parse(#"[x](<http://e.com> "Hi")"#)
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "http://e.com", title: "Hi")])
    }

    func testUnclosedQuoteTitleTreatedAsNoTitle() {
        // The destination still parses; the malformed title is ignored.
        let document = MarkdownParser().parse(#"[x](http://e.com "Hi)"#)
        guard case let .link(destination, title)? = document.spans.first?.kind else {
            return XCTFail("Expected a link span")
        }
        XCTAssertEqual(destination, "http://e.com")
        XCTAssertNil(title)
    }

    func testPointyDestinationWithUnbalancedParenParsesAsLink() {
        // A `(` inside a pointy-bracket destination is literal URL text. The
        // closing-paren scan must skip past the `>` before balancing, or the
        // unbalanced `(` swallows the link's own `)` and the construct degrades
        // to a bare autolink. (This is the form HTML import emits for such URLs.)
        let document = MarkdownParser().parse("[link](<https://ex.com/a(b>)")
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "https://ex.com/a(b", title: nil)]
        )
    }

    func testBalancedBareParensStillCountAsDestination() {
        // The pointy-skip must not regress balanced parens in a bare destination.
        let document = MarkdownParser().parse("[t](https://en.wikipedia.org/wiki/Foo_(bar))")
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "https://en.wikipedia.org/wiki/Foo_(bar)", title: nil)]
        )
    }

    func testJunkAfterClosingQuoteTreatedAsNoTitle() {
        let document = MarkdownParser().parse(#"[x](http://e.com "Hi" junk)"#)
        guard case let .link(destination, title)? = document.spans.first?.kind else {
            return XCTFail("Expected a link span")
        }
        XCTAssertEqual(destination, "http://e.com")
        XCTAssertNil(title)
    }

    // MARK: - Escaped delimiters inside titles

    func testDoubleQuotedTitleWithEscapedQuoteIsPreserved() {
        // CommonMark: `\"` inside a "…" title is literal content, not the close.
        let document = MarkdownParser().parse(#"[x](http://e.com "a \"b\" c")"#)
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "http://e.com", title: #"a "b" c"#)]
        )
    }

    func testSingleQuotedTitleWithEscapedQuoteIsPreserved() {
        let document = MarkdownParser().parse(##"[x](http://e.com 'a \'b\' c')"##)
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "http://e.com", title: #"a 'b' c"#)]
        )
    }

    func testParenthesizedTitleWithEscapedCloseParenIsPreserved() {
        let document = MarkdownParser().parse(#"[x](http://e.com (a \) b))"#)
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "http://e.com", title: "a ) b")]
        )
    }

    func testBackslashBeforeNonPunctuationStaysLiteralInTitle() {
        // A backslash before a non-punctuation character is not an escape.
        let document = MarkdownParser().parse(#"[x](http://e.com "a\zb")"#)
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "http://e.com", title: #"a\zb"#)]
        )
    }

    func testImageTitleWithEscapedQuoteIsPreserved() {
        let document = MarkdownParser().parse(#"![a](img.png "cap \"q\"")"#)
        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "a", destination: "img.png", title: #"cap "q""#)]
        )
    }

    func testHTMLExportEscapedQuoteTitleSurvivesAsEntity() {
        let html = MarkdownHTMLExporter.htmlBody(from: #"[x](http://e.com "say \"hi\"")"#)
        XCTAssertTrue(html.contains(#"title="say &quot;hi&quot;""#), html)
    }

    func testReferenceDefinitionTitleWithEscapedQuoteIsPreserved() {
        let title = referenceLinkTitle(in: "[link][id]\n\n[id]: https://e.com \"a \\\"b\\\" c\"")
        XCTAssertEqual(title, .some(#"a "b" c"#))
    }

    // MARK: - Reference definition titles

    /// Returns the title of the first span matching `kind` (link or image),
    /// or fails. Reference links coexist with other spans (e.g. the definition
    /// line), so we cannot assume the span is first.
    private func referenceLinkTitle(in source: String, isImage: Bool = false) -> String?? {
        let document = MarkdownParser().parse(source)
        for span in document.spans {
            switch span.kind {
            case let .link(_, title) where !isImage:
                return .some(title)
            case let .image(_, _, title) where isImage:
                return .some(title)
            default:
                continue
            }
        }
        return nil
    }

    func testReferenceLinkInheritsDoubleQuotedTitle() {
        let title = referenceLinkTitle(in: "[link][id]\n\n[id]: https://e.com \"T\"")
        XCTAssertEqual(title, .some("T"))
    }

    func testReferenceImageInheritsTitle() {
        let title = referenceLinkTitle(in: "![alt][id]\n\n[id]: img.png \"Cap\"", isImage: true)
        XCTAssertEqual(title, .some("Cap"))
    }

    func testCollapsedReferenceInheritsTitle() {
        let title = referenceLinkTitle(in: "[id][]\n\n[id]: https://e.com \"T\"")
        XCTAssertEqual(title, .some("T"))
    }

    func testShortcutReferenceInheritsTitle() {
        let title = referenceLinkTitle(in: "[id]\n\n[id]: https://e.com \"T\"")
        XCTAssertEqual(title, .some("T"))
    }

    func testReferenceLinkWithoutTitleHasNilTitle() {
        let title = referenceLinkTitle(in: "[link][id]\n\n[id]: https://e.com")
        XCTAssertEqual(title, .some(nil))
    }

    func testReferenceLinkSingleQuotedTitle() {
        let title = referenceLinkTitle(in: "[link][id]\n\n[id]: https://e.com 'T'")
        XCTAssertEqual(title, .some("T"))
    }

    func testReferenceLinkParenthesizedTitle() {
        let title = referenceLinkTitle(in: "[link][id]\n\n[id]: https://e.com (T)")
        XCTAssertEqual(title, .some("T"))
    }

    // MARK: - HTML export

    func testHTMLExportIncludesTitleForTitledLink() {
        let html = MarkdownHTMLExporter.htmlBody(from: #"[x](http://e.com "Hi")"#)
        XCTAssertTrue(html.contains(#"<a href="http://e.com" title="Hi">"#), html)
    }

    func testHTMLExportOmitsTitleForUntitledLink() {
        let html = MarkdownHTMLExporter.htmlBody(from: "[x](http://e.com)")
        XCTAssertTrue(html.contains(#"<a href="http://e.com">"#), html)
        XCTAssertFalse(html.contains("title="), html)
    }

    func testHTMLExportIncludesTitleForImage() {
        let html = MarkdownHTMLExporter.htmlBody(from: #"![a](img.png "Cap")"#)
        XCTAssertTrue(html.contains(#"title="Cap""#), html)
    }

    func testHTMLExportEscapesTitle() {
        let html = MarkdownHTMLExporter.htmlBody(from: #"[x](http://e.com "a<b>&c")"#)
        XCTAssertTrue(html.contains("&lt;b&gt;"), html)
        XCTAssertTrue(html.contains("&amp;"), html)
        XCTAssertFalse(html.contains("title=\"a<b>"), html)
    }
}
