import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinkActivationResolverTests: XCTestCase {
    func testResolvesInlineLinkWhenClickingVisibleLinkText() {
        let source = "Read [the docs](https://example.com/docs) today."

        let url = MarkdownLinkActivationResolver.url(in: source, characterLocation: location(of: "docs", in: source))

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testDoesNotResolveInlineLinkWhenClickingMarkup() {
        let source = "Read [the docs](https://example.com/docs) today."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "https://example.com/docs", in: source)
        )

        XCTAssertNil(url)
    }

    func testResolvesURIAutolink() {
        let source = "Open <https://example.com/docs> today."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "example.com", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testResolvesEmailAutolinkAsMailtoURL() {
        let source = "Email <hello@example.com> today."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "example.com", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "mailto:hello@example.com")
    }

    func testResolvesBareURL() {
        let source = "Open https://example.com/docs today."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "example.com", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testResolvesBareURLWithoutTrailingPunctuation() {
        let source = "Open https://example.com/docs."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "example.com", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testResolvesRelativeLinkAgainstDocumentURL() {
        let source = "Read [local notes](docs/topic.md)."
        let documentURL = URL(fileURLWithPath: "/Users/example/Notes/Project/README.md")

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: documentURL
        )

        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/Project/docs/topic.md")
    }

    func testResolvesPercentEncodedRelativeLinkAgainstDocumentURL() {
        let source = "Read [local notes](docs/topic%20one%20%28draft%29.md)."
        let documentURL = URL(fileURLWithPath: "/Users/example/Notes/Project/README.md")

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: documentURL
        )

        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/Project/docs/topic one (draft).md")
    }

    func testResolvesRelativeLinkWithFragmentAgainstDocumentURL() {
        let source = "Read [local notes](docs/topic%20one.md#daily-notes)."
        let documentURL = URL(fileURLWithPath: "/Users/example/Notes/Project/README.md")

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: documentURL
        )

        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/Project/docs/topic one.md")
    }

    func testResolvesReferenceStyleLinkAgainstDocumentURL() {
        let source = """
        Read [local notes][topic] today.

        [topic]: docs/topic%20one.md
        """
        let documentURL = URL(fileURLWithPath: "/Users/example/Notes/Project/README.md")

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: documentURL
        )

        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/Project/docs/topic one.md")
    }

    func testResolvesFileURLLink() {
        let source = "Open [local notes](file:///Users/example/Notes/topic%20one.md)."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source)
        )

        XCTAssertEqual(url?.isFileURL, true)
        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/topic one.md")
    }

    func testDoesNotResolveRemoteHostFileURL() {
        // `file://server/share` would mount a network volume / force
        // authentication when opened; only local file URLs are openable.
        let source = "Open [share](file://evil.example.com/share/secret.md)."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "share", in: source)
        )

        XCTAssertNil(url)
    }

    func testResolvesAbsoluteLocalPathLinkWithoutDocumentURL() {
        let source = "Open [local notes](/Users/example/Notes/topic%20one.md)."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: nil
        )

        XCTAssertEqual(url?.isFileURL, true)
        XCTAssertEqual(url?.path(percentEncoded: false), "/Users/example/Notes/topic one.md")
    }

    func testDoesNotResolveUnsupportedSchemeLink() {
        let source = "Open [unsafe link](javascript:alert%281%29)."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "unsafe", in: source)
        )

        XCTAssertNil(url)
    }

    func testDoesNotResolveRelativeLinkWithoutDocumentURL() {
        let source = "Read [local notes](docs/topic.md)."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: nil
        )

        XCTAssertNil(url)
    }

    func testDoesNotResolveEmptyRelativeLinkDestination() {
        let source = "Read [local notes]()."
        let documentURL = URL(fileURLWithPath: "/Users/example/Notes/README.md")

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "local", in: source),
            documentURL: documentURL
        )

        XCTAssertNil(url)
    }

    func testDoesNotResolveImageDestination() {
        let source = "Preview ![diagram](https://example.com/diagram.png)."

        let url = MarkdownLinkActivationResolver.url(in: source, characterLocation: location(of: "diagram", in: source))

        XCTAssertNil(url)
    }

    func testDoesNotResolveOutsideLinkText() {
        let source = "Read [the docs](https://example.com/docs) today."

        let url = MarkdownLinkActivationResolver.url(in: source, characterLocation: location(of: "today", in: source))

        XCTAssertNil(url)
    }

    func testResolvesLinkNestedInsideBold() {
        // The renderer styles a link inside `**…**` as a link (color, underline,
        // tooltip), so clicking it must activate even though containment dedup
        // drops the link from the primary span list.
        let source = "This is **[the docs](https://example.com/docs)** here."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "the docs", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testResolvesLinkNestedInsideItalic() {
        let source = "This is *[the docs](https://example.com/docs)* here."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "the docs", in: source)
        )

        XCTAssertEqual(url?.absoluteString, "https://example.com/docs")
    }

    func testDoesNotResolveLinkSyntaxInsideInlineCode() {
        // A code span binds tighter than the link: `[a](u)` inside `` ` ` `` is
        // literal text, not a clickable link.
        let source = "Type `[a](http://example.com)` verbatim."

        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: location(of: "http://example.com", in: source)
        )

        XCTAssertNil(url)
    }

    func testFileURIRetainsItsEncodedHeadingAndDecodesItsPathOnce() {
        let target = MarkdownLinkActivationResolver.target(
            forDestination: "file:///workspace/Survey%2520Map.md#%25%E6%B5%B7", documentURL: nil
        )
        XCTAssertEqual(target, .localFile(URL(fileURLWithPath: "/workspace/Survey%20Map.md"), heading: "#%25%E6%B5%B7"))
    }

    func testWebFragmentsStayOnTheExternalURL() {
        let target = MarkdownLinkActivationResolver.target(
            forDestination: "https://example.com/notes.md#details", documentURL: nil
        )
        XCTAssertEqual(target, .external(URL(string: "https://example.com/notes.md#details")!))
    }

    private func location(of needle: String, in source: String) -> Int {
        (source as NSString).range(of: needle).location
    }
}
