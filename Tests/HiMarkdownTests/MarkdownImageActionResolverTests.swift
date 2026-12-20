import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageActionResolverTests: XCTestCase {
    private let docURL = URL(fileURLWithPath: "/docs/note.md")

    private func location(of needle: String, in text: String) -> Int {
        (text as NSString).range(of: needle).location
    }

    func testResolvesRelativeLocalImageAgainstDocumentFolder() {
        let text = "see ![alt](pics/a.png) here"
        let loc = location(of: "alt", in: text)
        let info = MarkdownImageActionResolver.image(in: text, characterLocation: loc, documentURL: docURL)
        XCTAssertEqual(info?.destination, "pics/a.png")
        XCTAssertEqual(info?.localURL?.path, "/docs/pics/a.png")
    }

    func testResolvesImageFromParsedDocumentWithoutReparsing() {
        let text = "see ![alt](pics/a.png) here"
        let document = MarkdownParser().parse(text)
        let loc = location(of: "alt", in: text)

        let info = MarkdownImageActionResolver.image(
            in: document,
            source: text,
            characterLocation: loc,
            documentURL: docURL
        )

        XCTAssertEqual(info?.destination, "pics/a.png")
        XCTAssertEqual(info?.localURL?.path, "/docs/pics/a.png")
    }

    func testRemoteImageHasNoLocalURLButKeepsDestination() {
        let text = "![x](https://example.com/a.png)"
        let loc = location(of: "x", in: text)
        let info = MarkdownImageActionResolver.image(in: text, characterLocation: loc, documentURL: docURL)
        XCTAssertEqual(info?.destination, "https://example.com/a.png")
        XCTAssertNil(info?.localURL)
    }

    func testAbsoluteLocalPathResolves() {
        let text = "![a](/tmp/x.png)"
        let loc = location(of: "a]", in: text)
        let info = MarkdownImageActionResolver.image(in: text, characterLocation: loc, documentURL: docURL)
        XCTAssertEqual(info?.localURL?.path, "/tmp/x.png")
    }

    func testNonImageLocationReturnsNil() {
        let text = "plain text [a link](u) and more"
        XCTAssertNil(MarkdownImageActionResolver.image(
            in: text,
            characterLocation: location(of: "link", in: text),
            documentURL: docURL
        ))
        XCTAssertNil(MarkdownImageActionResolver.image(
            in: text,
            characterLocation: location(of: "plain", in: text),
            documentURL: docURL
        ))
    }
}
