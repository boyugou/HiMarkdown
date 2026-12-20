import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFootnoteNavigationTests: XCTestCase {
    private let source = "Text[^1] more.\n\n[^1]: The note body."

    private func loc(_ needle: String) -> Int { (source as NSString).range(of: needle).location }

    func testReferenceJumpsToDefinition() {
        let refLoc = loc("[^1]")               // the reference
        let defLoc = (source as NSString).range(of: "[^1]:").location
        let target = MarkdownFootnoteNavigation.counterpartLocation(in: source, characterLocation: refLoc + 1)
        XCTAssertEqual(target, defLoc)
    }

    func testDefinitionJumpsToFirstReference() {
        let defLoc = (source as NSString).range(of: "[^1]:").location
        let refLoc = loc("[^1]")
        let target = MarkdownFootnoteNavigation.counterpartLocation(in: source, characterLocation: defLoc + 2)
        XCTAssertEqual(target, refLoc)
    }

    func testNonFootnoteLocationReturnsNil() {
        XCTAssertNil(MarkdownFootnoteNavigation.counterpartLocation(in: source, characterLocation: loc("more")))
    }

    func testFootnoteBodyDoesNotActivateTheDefinitionMarker() {
        XCTAssertNil(MarkdownFootnoteNavigation.counterpartLocation(
            in: source,
            characterLocation: loc("The note body")
        ))
    }

    func testMultipleReferencesJumpToFirst() {
        let src = "A[^a] B[^a].\n\n[^a]: note."
        let ns = src as NSString
        let defLoc = ns.range(of: "[^a]:").location
        let firstRef = ns.range(of: "[^a]").location
        XCTAssertEqual(MarkdownFootnoteNavigation.counterpartLocation(in: src, characterLocation: defLoc + 1), firstRef)
    }

    func testReferenceWithoutDefinitionReturnsNil() {
        let src = "Orphan[^x] reference."
        XCTAssertNil(MarkdownFootnoteNavigation.counterpartLocation(
            in: src,
            characterLocation: (src as NSString).range(of: "[^x]").location + 1
        ))
    }
}
