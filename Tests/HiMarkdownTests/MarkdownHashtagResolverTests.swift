import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownHashtagResolverTests: XCTestCase {
    func testResolvesTagAtClick() {
        let source = "Tracking #project/active today."
        let location = (source as NSString).range(of: "project").location
        XCTAssertEqual(MarkdownHashtagResolver.tag(in: source, characterLocation: location), "#project/active")
    }

    func testClickOnHashSymbolResolves() {
        let source = "A #idea here."
        let hashLocation = (source as NSString).range(of: "#idea").location
        XCTAssertEqual(MarkdownHashtagResolver.tag(in: source, characterLocation: hashLocation), "#idea")
    }

    func testClickOutsideTagReturnsNil() {
        let source = "A #idea here."
        let outside = (source as NSString).range(of: "here").location
        XCTAssertNil(MarkdownHashtagResolver.tag(in: source, characterLocation: outside))
    }

    func testNoHashtagReturnsNil() {
        XCTAssertNil(MarkdownHashtagResolver.tag(in: "no tags at all", characterLocation: 3))
    }

    func testResolvesHashtagNestedInsideBold() {
        // A hashtag inside `**…**` is styled by the renderer, so a click must
        // resolve even though containment dedup drops it from the primary spans.
        let source = "Tracking **#project** now."
        let location = (source as NSString).range(of: "project").location
        XCTAssertEqual(MarkdownHashtagResolver.tag(in: source, characterLocation: location), "#project")
    }

    func testDoesNotResolveHashtagSyntaxInsideInlineCode() {
        let source = "Type `#notatag` verbatim."
        let location = (source as NSString).range(of: "notatag").location
        XCTAssertNil(MarkdownHashtagResolver.tag(in: source, characterLocation: location))
    }
}
