import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownWikilinkHashtagTests: XCTestCase {
    private func spans(in source: String) -> [MarkdownSpan] {
        MarkdownParser().parse(source).spans
    }

    func testParsesBareWikilink() {
        let source = "See [[Home]] today."
        let found = spans(in: source).first { span in
            if case .wikilink = span.kind { return true }
            return false
        }
        XCTAssertNotNil(found)
        guard case let .wikilink(target, displayText) = found!.kind else {
            return XCTFail("Expected wikilink kind")
        }
        XCTAssertEqual(target, "Home")
        XCTAssertEqual(displayText, "Home")
        XCTAssertEqual(found!.sourceRange, NSRange(location: 4, length: 8))
        XCTAssertEqual(found!.openingMarkupRange.length, 2)
        XCTAssertEqual(found!.closingMarkupRange.length, 2)
    }

    func testParsesWikilinkWithDisplayText() {
        let source = "[[notes/2024|TODO]]"
        let found = spans(in: source).first { span in
            if case .wikilink = span.kind { return true }
            return false
        }
        XCTAssertNotNil(found)
        guard case let .wikilink(target, displayText) = found!.kind else {
            return XCTFail("Expected wikilink kind")
        }
        XCTAssertEqual(target, "notes/2024")
        XCTAssertEqual(displayText, "TODO")
    }

    func testParsesSimpleHashtag() {
        let source = "Working on #projects today."
        let found = spans(in: source).first { span in
            if case .hashtag = span.kind { return true }
            return false
        }
        XCTAssertNotNil(found)
        guard case let .hashtag(name) = found!.kind else {
            return XCTFail("Expected hashtag kind")
        }
        XCTAssertEqual(name, "projects")
    }

    func testParsesNestedHashtag() {
        let source = "tagging #projects/alpha here"
        let found = spans(in: source).first { span in
            if case .hashtag = span.kind { return true }
            return false
        }
        XCTAssertNotNil(found)
        guard case let .hashtag(name) = found!.kind else {
            return XCTFail("Expected hashtag kind")
        }
        XCTAssertEqual(name, "projects/alpha")
    }

    func testDoesNotParseHeadingAsHashtag() {
        let source = "# Heading\n"
        let hashtags = spans(in: source).filter { span in
            if case .hashtag = span.kind { return true }
            return false
        }
        XCTAssertTrue(hashtags.isEmpty)
    }

    func testDoesNotParseEscapedHashtag() {
        let source = "this is \\#tag escaped"
        let hashtags = spans(in: source).filter { span in
            if case .hashtag = span.kind { return true }
            return false
        }
        XCTAssertTrue(hashtags.isEmpty)
    }

    func testHashtagInsideFencedCodeIsExcluded() {
        let source = "```\n#projects\n```\n"
        let hashtags = spans(in: source).filter { span in
            if case .hashtag = span.kind { return true }
            return false
        }
        XCTAssertTrue(hashtags.isEmpty)
    }

    // MARK: - nestedLinkSpans: inline-code precedence

    private func nestedLinkKinds(in source: String) -> [MarkdownSpan] {
        let parser = MarkdownParser()
        return parser.nestedLinkSpans(source, blocks: parser.parse(source).blocks)
    }

    func testLinkInsideInlineCodeSpanIsNotRestyled() {
        // CommonMark: a code span binds tighter than any link/hashtag/wikilink
        // syntax inside it. The nested-link restyle pass must drop these so the
        // `[a](b)` markup is left verbatim and uncolored.
        let nested = nestedLinkKinds(in: "Run `see [a](http://x) now` please")
        XCTAssertTrue(nested.allSatisfy {
            if case .link = $0.kind { return false }
            return true
        }, "Link inside an inline code span must not survive into the restyle pass")
    }

    func testHashtagInsideInlineCodeSpanIsNotRestyled() {
        let nested = nestedLinkKinds(in: "Type `git commit #5` verbatim")
        XCTAssertTrue(nested.allSatisfy {
            if case .hashtag = $0.kind { return false }
            return true
        }, "Hashtag inside an inline code span must not survive into the restyle pass")
    }

    func testWikilinkInsideInlineCodeSpanIsNotRestyled() {
        let nested = nestedLinkKinds(in: "Literal `[[Home]]` here")
        XCTAssertTrue(nested.allSatisfy {
            if case .wikilink = $0.kind { return false }
            return true
        }, "Wikilink inside an inline code span must not survive into the restyle pass")
    }

    func testAliasedWikilinkConcealsTargetPrefix() throws {
        // `[[wiki|Alias]]` displays only the alias, matching the HTML export;
        // the `wiki|` prefix conceals with the brackets and reveals on focus.
        let source = "see [[wiki|Alias]] here"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString

        let targetFont = try XCTUnwrap(
            rendered.attribute(.font, at: ns.range(of: "wiki|").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertLessThan(targetFont.pointSize, 1, "the target| prefix conceals with the markup")
        let aliasFont = try XCTUnwrap(
            rendered.attribute(.font, at: ns.range(of: "Alias").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertGreaterThan(aliasFont.pointSize, 1, "the alias stays visible")
    }

    func testPlainWikilinkKeepsTargetVisible() throws {
        let source = "see [[Home]] here"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let font = try XCTUnwrap(
            rendered.attribute(.font, at: ns.range(of: "Home").location, effectiveRange: nil) as? NSFont
        )
        XCTAssertGreaterThan(font.pointSize, 1)
    }

    func testLinkFullyContainingCodeSpanIsKept() {
        // A code span legitimately nested inside the link TEXT must not drop the
        // link: `[a `b` c](url)` is a real link whose label contains code.
        let nested = nestedLinkKinds(in: "[a `b` c](http://x)")
        let hasLink = nested.contains {
            if case .link = $0.kind { return true }
            return false
        }
        XCTAssertTrue(hasLink, "A link whose text contains a code span must be kept")
    }
}
