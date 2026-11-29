import XCTest
@testable import HiMarkdown
@testable import MarkdownRender
import EditorKit
import MarkdownExport

final class MarkdownHeadingAnchorTests: XCTestCase {
    func testSlugRules() {
        XCTAssertEqual(MarkdownHeadingAnchor.slug(for: "Hello World"), "hello-world")
        XCTAssertEqual(MarkdownHeadingAnchor.slug(for: "What's New?"), "whats-new")
        XCTAssertEqual(MarkdownHeadingAnchor.slug(for: "A — B (C)"), "a-b-c")
        XCTAssertEqual(MarkdownHeadingAnchor.slug(for: "Trailing  Spaces  "), "trailing-spaces")
    }

    func testResolvesFragmentToHeadingLocation() {
        let source = """
        # Intro

        See [details](#section-two) below.

        ## Section Two

        Body.
        """
        let ns = source as NSString
        let loc = MarkdownHeadingAnchor.headingLocation(forDestination: "#section-two", in: source)
        XCTAssertNotNil(loc)
        // The location should sit on the "## Section Two" line.
        let lineRange = ns.lineRange(for: NSRange(location: loc!, length: 0))
        XCTAssertTrue(ns.substring(with: lineRange).contains("Section Two"))
    }

    func testDuplicateHeadingsGetIndexedSlugs() {
        let source = "# Notes\n\ntext\n\n# Notes\n\nmore"
        let first = MarkdownHeadingAnchor.headingLocation(forDestination: "#notes", in: source)
        let second = MarkdownHeadingAnchor.headingLocation(forDestination: "#notes-1", in: source)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first, second)
        XCTAssertLessThan(first!, second!)
    }

    func testNonFragmentOrMissingReturnsNil() {
        let source = "# Heading\n\ntext"
        XCTAssertNil(MarkdownHeadingAnchor.headingLocation(forDestination: "https://example.com", in: source))
        XCTAssertNil(MarkdownHeadingAnchor.headingLocation(forDestination: "#no-such-heading", in: source))
        XCTAssertNil(MarkdownHeadingAnchor.headingLocation(forDestination: "#", in: source))
    }

    func testSharedAssignerIsCollisionAware() {
        var assigned: Set<String> = []
        XCTAssertEqual(MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: "Setup 1", assigned: &assigned), "setup-1")
        XCTAssertEqual(MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: "Setup", assigned: &assigned), "setup")
        // The second bare "Setup" must NOT take `setup-1` (owned by "Setup 1").
        XCTAssertEqual(MarkdownHeadingSlug.uniqueAnchorSlug(forHeadingText: "Setup", assigned: &assigned), "setup-2")
    }

    func testEditorAndExporterAgreeOnDuplicateNumberedSlugs() {
        // A literal-numbered heading colliding with an auto-suffixed duplicate:
        // exporter ids are setup-1, setup, setup-2. The naive per-base counter
        // (the bug) gave the 2nd "Setup" the id `setup-1` — colliding with
        // "Setup 1" — so `#setup-2` resolved to nothing in the editor.
        let source = "# Setup 1\n\n# Setup\n\n# Setup"
        let ns = source as NSString
        func line(_ loc: Int?) -> String {
            guard let loc else { return "<nil>" }
            return ns.substring(with: ns.lineRange(for: NSRange(location: loc, length: 0)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let setup1 = MarkdownHeadingAnchor.headingLocation(forDestination: "#setup-1", in: source)
        let setup = MarkdownHeadingAnchor.headingLocation(forDestination: "#setup", in: source)
        let setup2 = MarkdownHeadingAnchor.headingLocation(forDestination: "#setup-2", in: source)

        XCTAssertEqual(line(setup1), "# Setup 1")
        XCTAssertEqual(line(setup), "# Setup")
        // The previously-dead link must now resolve, to the LAST "# Setup".
        XCTAssertNotNil(setup2)
        XCTAssertEqual(line(setup2), "# Setup")
        XCTAssertGreaterThan(setup2!, setup!)

        // Cross-surface: the HTML exporter emits exactly those three ids.
        let html = MarkdownHTMLExporter.htmlBody(from: source, syntaxOptions: .default)
        XCTAssertTrue(html.contains(#"id="setup-1""#), html)
        XCTAssertTrue(html.contains(#"id="setup""#))
        XCTAssertTrue(html.contains(#"id="setup-2""#))
    }
}
