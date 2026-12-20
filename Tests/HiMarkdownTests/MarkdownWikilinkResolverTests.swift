import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownWikilinkResolverTests: XCTestCase {
    private let doc = URL(fileURLWithPath: "/notes/Index.md")

    func testResolvesSimpleWikilinkToSiblingMarkdownFile() {
        let source = "See [[Other Page]] for more."
        let location = (source as NSString).range(of: "Other").location
        let url = MarkdownWikilinkResolver.target(in: source, characterLocation: location, documentURL: doc)
        XCTAssertEqual(url?.path, "/notes/Other Page.md")
    }

    func testAliasedWikilinkUsesTargetNotLabel() {
        let url = MarkdownWikilinkResolver.fileURL(forWikilinkName: "Real Target|Shown Label", relativeTo: doc)
        XCTAssertEqual(url?.lastPathComponent, "Real Target.md")
    }

    func testNestedPathWikilink() {
        let url = MarkdownWikilinkResolver.fileURL(forWikilinkName: "sub/Deep", relativeTo: doc)
        XCTAssertEqual(url?.path, "/notes/sub/Deep.md")
    }

    func testExplicitExtensionKept() {
        let url = MarkdownWikilinkResolver.fileURL(forWikilinkName: "diagram.png", relativeTo: doc)
        XCTAssertEqual(url?.lastPathComponent, "diagram.png")
    }

    func testSectionAnchorStrippedFromTarget() {
        XCTAssertEqual(
            MarkdownWikilinkResolver.fileURL(forWikilinkName: "Page#Heading", relativeTo: doc)?.lastPathComponent,
            "Page.md"
        )
    }

    func testAliasAndSectionTogether() {
        XCTAssertEqual(
            MarkdownWikilinkResolver.fileURL(forWikilinkName: "Page#Heading|Label", relativeTo: doc)?.lastPathComponent,
            "Page.md"
        )
    }

    func testSameDocumentSectionAnchorHasNoFileTarget() {
        XCTAssertNil(MarkdownWikilinkResolver.fileURL(forWikilinkName: "#Heading", relativeTo: doc))
    }

    func testRejectsAbsoluteAndEscapingTargets() {
        XCTAssertNil(MarkdownWikilinkResolver.fileURL(forWikilinkName: "/etc/passwd", relativeTo: doc))
        XCTAssertNil(MarkdownWikilinkResolver.fileURL(forWikilinkName: "../secret", relativeTo: doc))
        XCTAssertNil(MarkdownWikilinkResolver.fileURL(forWikilinkName: "   ", relativeTo: doc))
    }

    /// Regression: a sibling folder sharing the directory's name prefix must not
    /// be treated as "inside" it (`/notes` ⊅ `/notesX`). A bare string `hasPrefix`
    /// would have allowed this escape.
    func testRejectsSiblingFolderSharingNamePrefix() {
        XCTAssertNil(MarkdownWikilinkResolver.fileURL(forWikilinkName: "../notesX/secret", relativeTo: doc))
    }

    func testPathContainmentRespectsComponentBoundaries() {
        XCTAssertTrue(MarkdownWikilinkResolver.path("/notes/a.md", isWithin: "/notes"))
        XCTAssertTrue(MarkdownWikilinkResolver.path("/notes/sub/a.md", isWithin: "/notes"))
        XCTAssertTrue(MarkdownWikilinkResolver.path("/notes", isWithin: "/notes"))   // the folder itself
        XCTAssertFalse(MarkdownWikilinkResolver.path("/notesX/a.md", isWithin: "/notes"))
        XCTAssertFalse(MarkdownWikilinkResolver.path("/other/a.md", isWithin: "/notes"))
    }

    func testClickOutsideWikilinkReturnsNil() {
        let source = "Plain [[Page]] text."
        let outside = (source as NSString).range(of: "text").location
        XCTAssertNil(MarkdownWikilinkResolver.target(in: source, characterLocation: outside, documentURL: doc))
    }

    func testNilWhenNoDocumentURL() {
        XCTAssertNil(MarkdownWikilinkResolver.target(in: "[[Page]]", characterLocation: 3, documentURL: nil))
    }

    func testResolvesWikilinkNestedInsideBold() {
        // The renderer styles a wikilink inside `**…**`, so clicking it must
        // resolve even though containment dedup drops it from the primary spans.
        let source = "See **[[Page]]** now."
        let location = (source as NSString).range(of: "Page").location
        XCTAssertEqual(
            MarkdownWikilinkResolver.target(in: source, characterLocation: location, documentURL: doc)?
                .standardizedFileURL.path,
            "/notes/Page.md"
        )
    }
}
