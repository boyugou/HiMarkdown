import XCTest
import MarkdownCore
@testable import MarkdownRender
@testable import HiMarkdown

/// A backslash before ASCII punctuation in a link destination is an escape, not
/// part of the path: tools that escape underscores (`foo\_bar.md`) write links
/// that must still resolve to the real file name.
final class MarkdownLinkDestinationEscapeTests: XCTestCase {
    private func destinations(in source: String) -> [String] {
        MarkdownParser().parse(source).spans.compactMap { span in
            if case let .link(destination, _) = span.kind { return destination }
            return nil
        }
    }

    func testEscapedUnderscoreInAnInlineDestinationIsResolved() {
        XCTAssertEqual(destinations(in: "[a](foo\\_bar.md)"), ["foo_bar.md"])
    }

    func testEscapedParenthesesInAnInlineDestinationAreResolved() {
        XCTAssertEqual(destinations(in: "[a](\\(foo\\))"), ["(foo)"])
        XCTAssertEqual(destinations(in: "[a](foo\\(and\\(bar\\))"), ["foo(and(bar)"])
    }

    func testEscapeInsideAnAngleBracketDestinationIsResolved() {
        XCTAssertEqual(destinations(in: "[a](<a\\_b.md>)"), ["a_b.md"])
    }

    func testBackslashBeforeAnOrdinaryCharacterStaysLiteral() {
        XCTAssertEqual(destinations(in: "[a](foo\\bar)"), ["foo\\bar"])
    }

    func testReferenceDefinitionDestinationIsResolved() {
        XCTAssertEqual(destinations(in: "[a][r]\n\n[r]: foo\\_bar.md"), ["foo_bar.md"])
    }

    func testClickResolvesAnEscapedFileNameToTheRealFile() {
        let source = "[notes](my\\_notes.md)"
        let url = MarkdownLinkActivationResolver.url(
            in: source,
            characterLocation: (source as NSString).range(of: "notes").location,
            documentURL: URL(fileURLWithPath: "/Users/example/Notes/README.md")
        )

        XCTAssertEqual(url?.lastPathComponent, "my_notes.md")
    }
}
