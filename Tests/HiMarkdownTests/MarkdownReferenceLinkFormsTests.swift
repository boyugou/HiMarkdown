import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Reference links resolve in all three CommonMark forms against a
/// `[label]: url` definition: full, collapsed, and shortcut.
final class MarkdownReferenceLinkFormsTests: XCTestCase {
    private func linkDestinations(in source: String) -> [String] {
        MarkdownParser().parse(source).spans.compactMap { span in
            if case .link(let destination, _) = span.kind { return destination }
            return nil
        }
    }

    func testFullReferenceLink() {
        XCTAssertEqual(
            linkDestinations(in: "[text][label]\n\n[label]: http://example.com/"),
            ["http://example.com/"]
        )
    }

    func testCollapsedReferenceLink() {
        XCTAssertEqual(
            linkDestinations(in: "[Google][]\n\n[Google]: http://google.com/"),
            ["http://google.com/"]
        )
    }

    func testShortcutReferenceLink() {
        XCTAssertEqual(
            linkDestinations(in: "[Google]\n\n[Google]: http://google.com/"),
            ["http://google.com/"]
        )
    }

    func testShortcutReferenceLabelIsCaseInsensitive() {
        XCTAssertEqual(
            linkDestinations(in: "[GOOGLE]\n\n[google]: http://google.com/"),
            ["http://google.com/"]
        )
    }

    func testUndefinedShortcutLabelDoesNotLink() {
        XCTAssertTrue(linkDestinations(in: "[Missing]\n\nNo definition here.").isEmpty)
    }
}
