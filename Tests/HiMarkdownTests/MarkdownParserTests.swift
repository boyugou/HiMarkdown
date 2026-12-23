import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownParserTests: XCTestCase {
    func testParsesHeadingWithSourceAndContentRanges() {
        let source = "# Title\n\nBody"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.count, 3)
        XCTAssertEqual(document.blocks[0].kind, .heading(level: 1))
        XCTAssertEqual(document.blocks[0].sourceRange, NSRange(location: 0, length: 7))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 5))
        XCTAssertEqual(document.blocks[1].kind, .blank)
        XCTAssertEqual(document.blocks[2].kind, .paragraph)
    }

    func testParsesHeadingWithTabAfterOpeningMarker() {
        let source = "#\tTitle"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks[0].kind, .heading(level: 1))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 5))
    }

    func testParsesEmptyHeadingAtEndOfLine() {
        let source = "###"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks[0].kind, .heading(level: 3))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 3, length: 0))
    }

    func testParsesIndentedEmptyHeadingAtEndOfLine() {
        let source = "  #"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks[0].kind, .heading(level: 1))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 3, length: 0))
    }

    func testParsesHeadingWithClosingMarkerOutsideContentRange() {
        let source = "## Title ##"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks[0].kind, .heading(level: 2))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 3, length: 5))
    }

    func testParsesIndentedHeadingWithClosingMarker() {
        let source = "  ## Title ##"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks[0].kind, .heading(level: 2))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 5))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 5, length: 5))
        XCTAssertEqual(document.blocks[0].trailingMarkupRange, NSRange(location: 10, length: 3))
    }

    func testSetextHeadingsStartFreshAfterLiteralContainers() {
        let containers = [
            "---\nkey: value\n---",
            "<!--\nHidden\n===\n-->",
            "<div>\nHidden\n===\n</div>\n",
            "```\nHidden\n===\n```",
            "$$\nHidden\n===\n$$",
        ]
        for container in containers {
            let source = container + "\nVisible\n===\n"
            let headings = MarkdownParser().parse(source).blocks.compactMap { block -> String? in
                guard case .heading = block.kind else { return nil }
                return (source as NSString).substring(with: block.contentRange)
            }
            XCTAssertEqual(headings, ["Visible"], container)
        }
    }

    func testHeadingAfterByteOrderMarkRetainsUnicodeTitle() throws {
        let source = "\u{FEFF}# 标题 🪶\n正文"
        let heading = try XCTUnwrap(MarkdownParser().parse(source).blocks.first)
        XCTAssertEqual(heading.kind, .heading(level: 1))
        XCTAssertEqual((source as NSString).substring(with: heading.contentRange), "标题 🪶")
    }

    func testParsesSetextHeadingWithSourceAndMarkupRanges() {
        let source = "Title\n====\nBody"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.heading(level: 1), .paragraph])
        XCTAssertEqual(document.blocks[0].sourceRange, NSRange(location: 0, length: 10))
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 6, length: 4))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 0, length: 5))
    }

    func testMultiLineSetextHeadingMergesAllPrecedingParagraphLines() {
        // Per CommonMark, every consecutive paragraph line before the underline
        // is part of the heading content.
        let source = "Line1\nLine2\n==="
        let document = MarkdownParser().parse(source)
        XCTAssertEqual(document.blocks.map(\.kind), [.heading(level: 1)])
        XCTAssertEqual((source as NSString).substring(with: document.blocks[0].contentRange), "Line1\nLine2")
        // Dash form too.
        let dash = MarkdownParser().parse("a\nb\nc\n---")
        XCTAssertEqual(dash.blocks.map(\.kind), [.heading(level: 2)])
    }

    func testParsesDashSetextHeadingAsLevelTwoInsteadOfThematicBreak() {
        let source = "Subtitle\n---\nBody"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.heading(level: 2), .paragraph])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 9, length: 3))
    }

    func testDoesNotParseSetextHeadingInsideFencedCodeBlock() {
        let source = """
        ```
        Title
        ---
        ```
        """
        let document = MarkdownParser().parse(source)

        XCTAssertFalse(document.blocks.contains { $0.kind == .heading(level: 2) })
    }

    func testParsesInlineSpansWithMarkupAndContentRanges() {
        let source = "This is **bold**, __also bold__, *italic*, _also italic_, ***both***, ___also both___, and `code` plus [link](https://example.com)."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [
                .strong,
                .strong,
                .emphasis,
                .emphasis,
                .strongEmphasis,
                .strongEmphasis,
                .code,
                .link(destination: "https://example.com", title: nil)
            ]
        )
        XCTAssertEqual(document.spans[0].sourceRange, (source as NSString).range(of: "**bold**"))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "bold"))
        XCTAssertEqual(document.spans[1].sourceRange, (source as NSString).range(of: "__also bold__"))
        XCTAssertEqual(document.spans[1].contentRange, (source as NSString).range(of: "also bold"))
        XCTAssertEqual(document.spans[2].sourceRange, (source as NSString).range(of: "*italic*"))
        XCTAssertEqual(document.spans[2].contentRange, (source as NSString).range(of: "italic"))
        XCTAssertEqual(document.spans[3].sourceRange, (source as NSString).range(of: "_also italic_"))
        XCTAssertEqual(document.spans[3].contentRange, (source as NSString).range(of: "also italic"))
        XCTAssertEqual(document.spans[4].sourceRange, (source as NSString).range(of: "***both***"))
        XCTAssertEqual(document.spans[4].contentRange, (source as NSString).range(of: "both"))
        XCTAssertEqual(document.spans[5].sourceRange, (source as NSString).range(of: "___also both___"))
        XCTAssertEqual(document.spans[5].contentRange, (source as NSString).range(of: "also both"))
        XCTAssertEqual(document.spans[6].contentRange, (source as NSString).range(of: "code"))
        XCTAssertEqual(document.spans[7].contentRange, (source as NSString).range(of: "link"))
    }

    func testParsesStrikethroughSpanWithMarkupAndContentRanges() {
        let source = "Mark ~~deleted~~ text."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.strikethrough])
        XCTAssertEqual(document.spans[0].sourceRange, (source as NSString).range(of: "~~deleted~~"))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "deleted"))
    }

    func testDoesNotParseEscapedEmphasisDelimiter() {
        let source = #"This is \*literal\* text."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape, .escape])
        XCTAssertEqual(document.spans.map(\.openingMarkupRange), [
            (source as NSString).range(of: #"\*"#),
            (source as NSString).range(of: #"\*"#, options: .backwards)
        ].map { NSRange(location: $0.location, length: 1) })
    }

    func testDoesNotParseUnderscoreEmphasisInsideWords() {
        let source = "Keep snake_case_value, foo__bar__baz, and value___both___suffix literal."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [])
    }

    func testParsesUnderscoreEmphasisAtWordBoundaries() {
        let source = "This is _italic_, __strong__, and ___both___."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.emphasis, .strong, .strongEmphasis])
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "italic"))
        XCTAssertEqual(document.spans[1].contentRange, (source as NSString).range(of: "strong"))
        XCTAssertEqual(document.spans[2].contentRange, (source as NSString).range(of: "both"))
    }

    func testDoesNotParseEscapedInlineCodeDelimiter() {
        let source = #"This is \`literal\` text."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape, .escape])
    }

    func testParsesCodeSpanWithLongerBacktickDelimiter() {
        let source = "Use ``code ` tick`` here."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.code])
        XCTAssertEqual(document.spans[0].sourceRange, (source as NSString).range(of: "``code ` tick``"))
        XCTAssertEqual(document.spans[0].openingMarkupRange, (source as NSString).range(of: "``"))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "code ` tick"))
        XCTAssertEqual(document.spans[0].closingMarkupRange, NSRange(location: 17, length: 2))
    }

    func testNormalizesPaddedCodeSpanContentRange() {
        let source = "Use ` code ` here."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.code])
        XCTAssertEqual(document.spans[0].openingMarkupRange, NSRange(location: 4, length: 2))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "code"))
        XCTAssertEqual(document.spans[0].closingMarkupRange, NSRange(location: 10, length: 2))
    }

    func testPreservesAllSpaceCodeSpanContentRange() {
        let source = "Use `   ` here."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.code])
        XCTAssertEqual(document.spans[0].contentRange, NSRange(location: 5, length: 3))
    }

    func testParsesURIAutolinkWithMarkupAndContentRanges() {
        let source = "Visit <https://example.com/docs> today."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/docs", title: nil)])
        XCTAssertEqual(document.spans[0].sourceRange, (source as NSString).range(of: "<https://example.com/docs>"))
        XCTAssertEqual(document.spans[0].openingMarkupRange, (source as NSString).range(of: "<"))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "https://example.com/docs"))
        XCTAssertEqual(document.spans[0].closingMarkupRange, (source as NSString).range(of: ">"))
    }

    func testParsesEmailAutolinkWithMailtoDestination() {
        let source = "Email <hello@example.com> today."
        let document = MarkdownParser().parse(source)
        let span = try! XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "mailto:hello@example.com", title: nil)])
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "hello@example.com"))
    }

    func testParsesBareHTTPURLAsLink() throws {
        let source = "Read https://example.com/docs today."
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/docs", title: nil)])
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "https://example.com/docs"))
        XCTAssertEqual(span.contentRange, span.sourceRange)
        XCTAssertEqual(span.openingMarkupRange.length, 0)
        XCTAssertEqual(span.closingMarkupRange.length, 0)
    }

    func testBareURLDoesNotIncludeSentencePunctuation() throws {
        let source = "Read https://example.com/docs, then continue."
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/docs", title: nil)])
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "https://example.com/docs"))
    }

    func testBareURLKeepsBalancedParentheses() {
        let source = "Read https://example.com/function(arg) today."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "https://example.com/function(arg)", title: nil)]
        )
    }

    func testBareURLTrimsUnbalancedTrailingParenthesis() {
        let source = "(Read https://example.com/docs)."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/docs", title: nil)])
    }

    func testDoesNotParseEscapedAutolink() {
        let source = #"Visit \<https://example.com> today."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape])
    }

    func testDoesNotParseEscapedLink() {
        let source = #"Read \[Docs](https://example.com)."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape])
    }

    func testAnEscapedExclamationMarkIsFollowedByALink() {
        let source = #"Look \![Alt](image.png)."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape, .link(destination: "image.png", title: nil)])
    }

    func testDoesNotParseBackslashBeforeLetterAsEscape() {
        let source = #"Keep \word literal."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [])
    }

    func testBackslashRunsPreserveAlternatingEscapeSemantics() {
        let source = #"\\ \\\* \\\\*"#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.escape, .escape, .escape, .escape, .escape])
        XCTAssertEqual(document.spans.map(\.sourceRange), [
            NSRange(location: 0, length: 2),
            NSRange(location: 3, length: 2),
            NSRange(location: 5, length: 2),
            NSRange(location: 8, length: 2),
            NSRange(location: 10, length: 2)
        ])
    }

    func testParsesLinkDestinationWithOptionalTitle() {
        let source = #"Read [Docs](https://example.com "Docs site")."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com", title: "Docs site")])
        XCTAssertEqual(
            document.spans[0].sourceRange,
            (source as NSString).range(of: #"[Docs](https://example.com "Docs site")"#)
        )
        XCTAssertEqual(
            document.spans[0].closingMarkupRange,
            (source as NSString).range(of: #"](https://example.com "Docs site")"#)
        )
    }

    func testParsesImageDestinationWithOptionalTitle() {
        let source = #"Look ![Diagram](images/diagram.png "System diagram")."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "Diagram", destination: "images/diagram.png", title: "System diagram")]
        )
        XCTAssertEqual(
            document.spans[0].sourceRange,
            (source as NSString).range(of: #"![Diagram](images/diagram.png "System diagram")"#)
        )
        XCTAssertEqual(
            document.spans[0].closingMarkupRange,
            (source as NSString).range(of: #"](images/diagram.png "System diagram")"#)
        )
    }

    func testParsesLinkDestinationContainingBalancedParentheses() {
        let source = "Read [API](https://example.com/function(arg)) now."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.link(destination: "https://example.com/function(arg)", title: nil)]
        )
        XCTAssertEqual(
            document.spans[0].sourceRange,
            (source as NSString).range(of: "[API](https://example.com/function(arg))")
        )
        XCTAssertEqual(
            document.spans[0].closingMarkupRange,
            (source as NSString).range(of: "](https://example.com/function(arg))")
        )
    }

    func testParsesAngleBracketLinkDestinationContainingWhitespace() {
        let source = "Read [Spec](<https://example.com/a b>) now."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/a b", title: nil)])
        XCTAssertEqual(
            document.spans[0].sourceRange,
            (source as NSString).range(of: "[Spec](<https://example.com/a b>)")
        )
        XCTAssertEqual(
            document.spans[0].closingMarkupRange,
            (source as NSString).range(of: "](<https://example.com/a b>)")
        )
    }

    func testParsesLinkDestinationContainingEscapedClosingParenthesis() {
        let source = #"Read [API](https://example.com/a\)b) now."#
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/a)b", title: nil)])
        XCTAssertEqual(
            document.spans[0].sourceRange,
            (source as NSString).range(of: #"[API](https://example.com/a\)b)"#)
        )
        XCTAssertEqual(
            document.spans[0].closingMarkupRange,
            (source as NSString).range(of: #"](https://example.com/a\)b)"#)
        )
    }

    func testParsesLinkLabelContainingNestedBrackets() throws {
        let source = "Read [See [API]](https://example.com) now."
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com", title: nil)])
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "[See [API]](https://example.com)"))
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "See [API]"))
    }

    func testBareURLInsideInlineLinkLabelDoesNotCreateNestedSpan() throws {
        let source = "Read [https://example.com](https://target.test) now."
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://target.test", title: nil)])
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "[https://example.com](https://target.test)"))
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "https://example.com"))
    }

    func testBareURLInsideImageAltTextDoesNotCreateNestedSpan() throws {
        let source = "Look ![https://example.com](images/pic.png) here."
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "https://example.com", destination: "images/pic.png", title: nil)]
        )
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "![https://example.com](images/pic.png)"))
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "https://example.com"))
    }

    func testParsesFullReferenceLink() throws {
        let source = """
        Read [the docs][Docs Ref] today.

        [docs ref]: https://example.com/docs "Docs"
        """
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "https://example.com/docs", title: "Docs")])
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "[the docs][Docs Ref]"))
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "the docs"))
    }

    func testParsesCollapsedReferenceLink() {
        let source = """
        Read [Docs][] today.

        [docs]: docs/topic.md
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "docs/topic.md", title: nil)])
    }

    func testParsesShortcutReferenceLink() {
        let source = """
        Read [Docs] today.

        [docs]: docs/topic.md
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "docs/topic.md", title: nil)])
    }

    func testReferenceDefinitionsAreCaseInsensitiveAndFirstDefinitionWins() {
        let source = """
        Read [Docs][] today.

        [DOCS]: first.md
        [docs]: second.md
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "first.md", title: nil)])
    }

    func testParsesReferenceDefinitionAsMetadataBlock() {
        let source = """
        Read [Docs][] today.

        [docs]: docs/topic.md "Docs"
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph, .blank, .referenceDefinition])
        XCTAssertEqual(document.blocks[2].sourceRange, (source as NSString).range(of: #"[docs]: docs/topic.md "Docs""#))
        XCTAssertEqual(document.spans.map(\.kind), [.link(destination: "docs/topic.md", title: "Docs")])
    }

    func testDoesNotParseReferenceDefinitionInsideFencedCodeBlock() {
        let source = """
        [Docs]

        ```
        [docs]: https://example.com
        ```
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [])
    }

    func testParsesFullReferenceImage() throws {
        let source = """
        Look ![System diagram][diagram ref] here.

        [diagram ref]: images/diagram.png "System diagram"
        """
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "System diagram", destination: "images/diagram.png", title: "System diagram")]
        )
        XCTAssertEqual(span.sourceRange, (source as NSString).range(of: "![System diagram][diagram ref]"))
        XCTAssertEqual(span.openingMarkupRange, (source as NSString).range(of: "!["))
        XCTAssertEqual(span.contentRange, (source as NSString).range(of: "System diagram"))
    }

    func testParsesCollapsedReferenceImage() {
        let source = """
        Look ![Diagram][] here.

        [diagram]: images/diagram.png
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "Diagram", destination: "images/diagram.png", title: nil)]
        )
    }

    func testParsesShortcutReferenceImage() {
        let source = """
        Look ![Diagram] here.

        [diagram]: images/diagram.png
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "Diagram", destination: "images/diagram.png", title: nil)]
        )
    }

    func testParsesTwoTrailingSpacesAsHardLineBreak() throws {
        let source = "First line  \nSecond line"
        let document = MarkdownParser().parse(source)
        let span = try XCTUnwrap(document.spans.first)

        XCTAssertEqual(document.spans.map(\.kind), [.hardLineBreak])
        XCTAssertEqual(span.sourceRange, NSRange(location: 10, length: 2))
        XCTAssertEqual(span.openingMarkupRange, NSRange(location: 10, length: 2))
    }

    func testParsesBackslashBeforeLineEndingAsHardLineBreak() {
        let source = "First line\\\nSecond line"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.hardLineBreak])
    }

    func testDoesNotParseHardLineBreakInsideFencedCodeBlock() {
        let source = "```\ncode  \n```"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [])
    }

    func testParsesQuoteListAndFenceBlocksWithMarkupRanges() {
        let source = "> Quote\n- Item\n12. Ordered\n```swift"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.blocks.map(\.kind),
            [.quote, .unorderedListItem, .orderedListItem, .fencedCodeDelimiter, .fencedCodeBlock(language: "swift")]
        )
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 5))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 8, length: 2))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 10, length: 4))
        XCTAssertEqual(document.blocks[2].markupRange, NSRange(location: 15, length: 4))
        XCTAssertEqual(document.blocks[2].contentRange, NSRange(location: 19, length: 7))
        XCTAssertEqual(document.blocks[3].markupRange, NSRange(location: 27, length: 8))
    }

    func testParsesIndentedBlockquote() {
        let source = "  > Quote"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.quote])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 4))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 4, length: 5))
    }

    func testParsesBlockquoteWithTabAfterMarker() {
        let source = ">\tQuote"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.quote])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 5))
    }

    func testDoesNotParseOrderedListWithoutSpaceAfterMarker() {
        let source = "1.Not a list"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph])
    }

    func testParsesEmptyOrderedListItemAtEndOfLine() {
        let source = "1.\n2)"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.orderedListItem, .orderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 0))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 3, length: 2))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 5, length: 0))
    }

    func testParsesParenMarkerAsOrderedListItem() {
        let source = "7) Ordered item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.orderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 3, length: 12))
    }

    func testParsesOrderedListItemWithTabAfterMarker() {
        let source = "1.\tOrdered item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.orderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 3, length: 12))
    }

    func testParsesIndentedOrderedListItem() {
        let source = "  3. Nested item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.orderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 5))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 5, length: 11))
    }

    func testParsesPlusMarkerAsUnorderedListItem() {
        let source = "+ Plus item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.unorderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 9))
    }

    func testParsesEmptyUnorderedListItemAtEndOfLine() {
        let source = "-\n+\n*"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.unorderedListItem, .unorderedListItem, .unorderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 1))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 1, length: 0))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 2, length: 1))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(document.blocks[2].markupRange, NSRange(location: 4, length: 1))
        XCTAssertEqual(document.blocks[2].contentRange, NSRange(location: 5, length: 0))
    }

    func testParsesUnorderedListItemWithTabAfterMarker() {
        let source = "-\tList item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.unorderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 2, length: 9))
    }

    func testParsesIndentedUnorderedListItem() {
        let source = "  - Nested item"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.unorderedListItem])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 4))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 4, length: 11))
    }

    func testParsesFencedCodeBlockAndExcludesInlineSpansInsideIt() {
        let source = """
        Before **strong**
        ```swift
        let sample = "**not strong**"
        [not a link](https://example.com)
        ```
        After `code`
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual(
            (source as NSString).substring(with: codeBlock.contentRange),
            "let sample = \"**not strong**\"\n[not a link](https://example.com)"
        )
        XCTAssertEqual(document.spans.map(\.kind), [.strong, .code])
    }

    func testFencedCodeContentDoesNotLeakLineBlocks() {
        let source = """
        Before
        ```swift
        # Not a Heading
        - not a list
        ``` not closing
        ```
        After
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual(
            (source as NSString).substring(with: codeBlock.contentRange),
            "# Not a Heading\n- not a list\n``` not closing"
        )
        XCTAssertFalse(document.blocks.contains { block in
            if case .heading = block.kind {
                return (source as NSString).substring(with: block.sourceRange).contains("Not a Heading")
            }
            return false
        })
        XCTAssertFalse(document.blocks.contains { block in
            block.kind == .unorderedListItem
                && (source as NSString).substring(with: block.sourceRange).contains("not a list")
        })
        XCTAssertEqual(document.blocks.filter { $0.kind == .fencedCodeDelimiter }.count, 2)
    }

    func testParsesIndentedFencedCodeBlockAndExcludesInlineSpansInsideIt() {
        let source = """
        Before **strong**
          ```swift
        let sample = "**not strong**"
          ```
        After `code`
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual((source as NSString).substring(with: codeBlock.contentRange), "let sample = \"**not strong**\"")
        XCTAssertEqual(document.spans.map(\.kind), [.strong, .code])
    }

    func testParsesTildeFencedCodeBlockAndExcludesInlineSpansInsideIt() {
        let source = """
        Before **strong**
        ~~~swift
        let sample = "**not strong**"
        ~~~
        After `code`
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual((source as NSString).substring(with: codeBlock.contentRange), "let sample = \"**not strong**\"")
        XCTAssertEqual(document.spans.map(\.kind), [.strong, .code])
    }

    func testDoesNotCloseBacktickFenceWithTildeFence() {
        let source = """
        ```swift
        let sample = 1
        ~~~
        outside text
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual(
            (source as NSString).substring(with: codeBlock.contentRange),
            "let sample = 1\n~~~\noutside text"
        )
    }

    func testParsesLongerFencedCodeMarkerLanguageAfterFullMarker() {
        let source = """
        ````swift
        let sample = "```"
        ````
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual((source as NSString).substring(with: codeBlock.contentRange), #"let sample = "```""#)
    }

    func testClosesFencedCodeBlockWithLongerMatchingMarker() {
        let source = """
        ```swift
        let sample = 1
        ````
        After `code`
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual((source as NSString).substring(with: codeBlock.contentRange), "let sample = 1")
        XCTAssertEqual(document.spans.map(\.kind), [.code])
    }

    func testDoesNotCloseFenceWhenMarkerHasNonWhitespaceSuffix() {
        let source = """
        ```swift
        ``` not closing
        let sample = 1
        ```
        After `code`
        """
        let document = MarkdownParser().parse(source)
        let codeBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .fencedCodeBlock(language: "swift") })

        XCTAssertEqual((source as NSString).substring(with: codeBlock.contentRange), "``` not closing\nlet sample = 1")
        XCTAssertEqual(document.spans.map(\.kind), [.code])
    }

    func testDoesNotParseEmphasisInsideStrongMarkup() {
        let source = "This is **bold** text."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.strong])
    }

    func testDoesNotParseNestedStrongOrEmphasisInsideStrongEmphasisMarkup() {
        let source = "This is ***bold italic*** text."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.strongEmphasis])
    }

    func testParsesThematicBreakAsBlock() {
        let source = "Before\n\n---\nAfter"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph, .blank, .thematicBreak, .paragraph])
        XCTAssertEqual(document.blocks[2].sourceRange, NSRange(location: 8, length: 3))
        XCTAssertEqual(document.blocks[2].markupRange, NSRange(location: 8, length: 3))
    }

    func testParsesSpacedThematicBreakBeforeListItem() {
        let source = "Before\n- - -\nAfter"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph, .thematicBreak, .paragraph])
        XCTAssertEqual(document.blocks[1].sourceRange, NSRange(location: 7, length: 5))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 7, length: 5))
    }

    func testParsesDocumentStartFrontMatterAsMetadataBlock() {
        let source = """
        ---
        title: Draft
        tags:
          - writing
        ---
        # Body
        """
        let document = MarkdownParser().parse(source)
        let frontMatter = try! XCTUnwrap(document.blocks.first { $0.kind == .frontMatter })

        XCTAssertTrue(document.blocks.contains { $0.kind == .heading(level: 1) })
        XCTAssertFalse(document.blocks.contains { $0.kind == .thematicBreak })
        XCTAssertEqual(frontMatter.sourceRange, NSRange(location: 0, length: 38))
        XCTAssertEqual(frontMatter.markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(frontMatter.trailingMarkupRange, NSRange(location: 35, length: 3))
        XCTAssertEqual(
            (source as NSString).substring(with: frontMatter.contentRange),
            "title: Draft\ntags:\n  - writing"
        )
    }

    func testYAMLFrontMatterClosesOnEllipsisTerminator() {
        // YAML allows `...` as a document-end marker; a `---`-opened block may
        // close on it. The body after must still parse.
        let source = "---\ntitle: Draft\n...\n# Body"
        let document = MarkdownParser().parse(source)
        let frontMatter = try! XCTUnwrap(document.blocks.first { $0.kind == .frontMatter })
        XCTAssertEqual((source as NSString).substring(with: frontMatter.contentRange), "title: Draft")
        XCTAssertTrue(document.blocks.contains { $0.kind == .heading(level: 1) })
    }

    func testTomlFrontMatterDoesNotCloseOnEllipsis() {
        // `...` is a YAML-only terminator; a `+++` (TOML) block must not close on it.
        let source = "+++\ntitle = \"Draft\"\n...\nbody"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.blocks.contains { $0.kind == .frontMatter })
    }

    func testWhitespaceOnlyLineCountsAsBlank() {
        // Per CommonMark, a line containing only spaces or tabs is a blank line
        // and separates paragraphs — `"a\n   \nb"` is two paragraphs, not one
        // with a stray break.
        let document = MarkdownParser().parse("a\n   \nb")
        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph, .blank, .paragraph])
        let tabDoc = MarkdownParser().parse("a\n\t\nb")
        XCTAssertEqual(tabDoc.blocks.map(\.kind), [.paragraph, .blank, .paragraph])
    }

    func testDetailsBodyMarkdownRendersBetweenBlankLines() {
        // CommonMark: the blank line after `<summary>` closes the HTML
        // block so the body between the tags is reparsed as Markdown (the
        // standard collapsible-with-Markdown pattern). Guards against making
        // `<details>` swallow its body as raw HTML.
        let source = "<details>\n<summary>More</summary>\n\nSome **bold** body.\n\n</details>"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(
            document.blocks.contains { $0.kind == .paragraph },
            "the details body must reparse as a Markdown paragraph"
        )
        XCTAssertTrue(
            document.spans.contains { $0.kind == .strong },
            "Markdown inside the details body must be parsed"
        )
    }

    func testParsesAllowListedHTMLBlock() {
        let source = "<details>\n<summary>x</summary>\nbody\n</details>"
        let document = MarkdownParser().parse(source)
        let htmlBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .htmlBlock })
        XCTAssertEqual(htmlBlock.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        XCTAssertFalse(document.blocks.contains { $0.kind == .paragraph })
    }

    func testInlineMarkdownInsideContiguousRawHTMLBlockIsNotParsed() {
        // A contiguous raw HTML block is kept verbatim; markdown-like inline
        // syntax inside it must not be parsed as spans (which would conceal the
        // markers and restyle the raw source when the caret is off the line).
        let source = "<table>\n<tr><td>see **bold** text</td></tr>\n</table>"
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(document.blocks.contains { $0.kind == .htmlBlock }, "expected a raw HTML block")
        XCTAssertFalse(
            document.spans.contains { $0.kind == .strong },
            "inline markdown inside a raw HTML block must not be parsed as a span"
        )
    }

    func testNonAllowListedHTMLStaysParagraph() {
        let document = MarkdownParser().parse("<script>\nx\n</script>")
        XCTAssertFalse(document.blocks.contains { $0.kind == .htmlBlock })
        XCTAssertTrue(document.blocks.contains { $0.kind == .paragraph })
    }

    func testHTMLBlockEndsAtBlankLine() {
        let source = "<div>\nx\n</div>\n\nAfter"
        let document = MarkdownParser().parse(source)
        let htmlBlock = try! XCTUnwrap(document.blocks.first { $0.kind == .htmlBlock })
        XCTAssertEqual((source as NSString).substring(with: htmlBlock.sourceRange), "<div>\nx\n</div>")
        XCTAssertTrue(document.blocks.contains { $0.kind == .paragraph })
    }

    func testDoesNotParseLaterThematicBreakAsFrontMatter() {
        let source = "Intro\n---\nBody"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.heading(level: 2), .paragraph])
        XCTAssertFalse(document.blocks.contains { $0.kind == .frontMatter })
    }

    func testExcludesInlineSpansInsideFrontMatter() {
        let source = """
        ---
        title: **Draft**
        ---
        Body **strong**
        """
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.strong])
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "strong"))
    }

    func testParsesTomlFrontMatterWithMatchedPlusDelimiters() {
        let source = """
        +++
        title = "Draft"
        +++
        # Body
        """
        let document = MarkdownParser().parse(source)
        let frontMatter = try! XCTUnwrap(document.blocks.first { $0.kind == .frontMatter })

        XCTAssertTrue(document.blocks.contains { $0.kind == .heading(level: 1) })
        XCTAssertEqual(frontMatter.markupRange, NSRange(location: 0, length: 3))
        XCTAssertEqual(frontMatter.trailingMarkupRange, NSRange(location: 20, length: 3))
        XCTAssertEqual((source as NSString).substring(with: frontMatter.contentRange), #"title = "Draft""#)
    }

    func testDoesNotParseMismatchedFrontMatterDelimiters() {
        let source = """
        ---
        title = "Draft"
        +++
        # Body
        """
        let document = MarkdownParser().parse(source)

        XCTAssertFalse(document.blocks.contains { $0.kind == .frontMatter })
        XCTAssertTrue(document.blocks.contains { $0.kind == .heading(level: 1) })
    }

    func testParsesSingleLineHTMLCommentAsMetadataBlock() {
        let source = "Before\n<!-- hidden **note** -->\nAfter **strong**"
        let document = MarkdownParser().parse(source)
        let comment = try! XCTUnwrap(document.blocks.first { $0.kind == .htmlComment })

        XCTAssertEqual(document.blocks.map(\.kind), [.paragraph, .paragraph, .htmlComment])
        XCTAssertEqual(comment.sourceRange, (source as NSString).range(of: "<!-- hidden **note** -->"))
        XCTAssertEqual(comment.markupRange, (source as NSString).range(of: "<!--"))
        XCTAssertEqual(comment.trailingMarkupRange, (source as NSString).range(of: "-->"))
        XCTAssertEqual((source as NSString).substring(with: comment.contentRange), " hidden **note** ")
        XCTAssertEqual(document.spans.map(\.kind), [.strong])
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "strong"))
    }

    func testParsesMultilineHTMLCommentAsMetadataBlock() {
        let source = """
        Before
        <!--
        hidden **note**
        -->
        After
        """
        let document = MarkdownParser().parse(source)
        let comment = try! XCTUnwrap(document.blocks.first { $0.kind == .htmlComment })

        XCTAssertEqual(comment.sourceRange, NSRange(location: 7, length: 24))
        XCTAssertEqual(comment.markupRange, NSRange(location: 7, length: 4))
        XCTAssertEqual(comment.trailingMarkupRange, NSRange(location: 28, length: 3))
        XCTAssertFalse(document.spans.contains { $0.kind == .strong })
    }

    func testDoesNotParseHTMLCommentInsideFencedCodeBlock() {
        let source = """
        ```
        <!-- not comment -->
        ```
        """
        let document = MarkdownParser().parse(source)

        XCTAssertFalse(document.blocks.contains { $0.kind == .htmlComment })
        XCTAssertTrue(document.blocks.contains { $0.kind == .fencedCodeBlock(language: nil) })
    }

    func testLeadingTabOpensIndentedCodeBlock() {
        // A leading tab equates to four columns per CommonMark.
        let document = MarkdownParser().parse("\tcode here")
        XCTAssertEqual(document.blocks.map(\.kind), [.indentedCodeBlock])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 1))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 1, length: 9))
    }

    func testParsesFourSpaceIndentedLineAsCodeBlock() {
        // The blank lines matter: an indented line directly under paragraph text
        // continues the paragraph instead (see MarkdownIndentedContinuationTests).
        let source = "Before\n\n    ---\n\nAfter"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.blocks.map(\.kind),
            [.paragraph, .blank, .indentedCodeBlock, .blank, .paragraph]
        )
        XCTAssertEqual(document.blocks[2].markupRange, NSRange(location: 8, length: 4))
        XCTAssertEqual(document.blocks[2].contentRange, NSRange(location: 12, length: 3))
    }

    func testExcludesInlineSpansInsideIndentedCodeBlock() {
        let source = "Before **strong**\n\n    **not strong**\n\nAfter `code`"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.spans.map(\.kind), [.strong, .code])
    }

    func testParsesImageSpanWithAltTextAndDestination() {
        let source = "Look ![Alt text](images/pic.png) here."
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(
            document.spans.map(\.kind),
            [.image(altText: "Alt text", destination: "images/pic.png", title: nil)]
        )
        XCTAssertEqual(document.spans[0].sourceRange, (source as NSString).range(of: "![Alt text](images/pic.png)"))
        XCTAssertEqual(document.spans[0].contentRange, (source as NSString).range(of: "Alt text"))
    }

    func testParsesTaskListItemsWithCheckboxState() {
        let source = "- [ ] Todo\n- [x] Done\n- [X] Also done"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [
            .taskListItem(isCompleted: false),
            .taskListItem(isCompleted: true),
            .taskListItem(isCompleted: true)
        ])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 6))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 6, length: 4))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 11, length: 6))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 17, length: 4))
    }

    func testParsesPlusAndStarTaskListItems() {
        let source = "+ [ ] Todo\n* [x] Done"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [
            .taskListItem(isCompleted: false),
            .taskListItem(isCompleted: true)
        ])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 6))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 6, length: 4))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 11, length: 6))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 17, length: 4))
    }

    func testParsesTaskListItemWithTabsAroundCheckbox() {
        let source = "-\t[ ]\tTodo"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.taskListItem(isCompleted: false)])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 6))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 6, length: 4))
    }

    func testParsesEmptyTaskListItemWithoutTrailingContent() {
        let source = "- [ ]\n- [x]"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [
            .taskListItem(isCompleted: false),
            .taskListItem(isCompleted: true)
        ])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 5))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 5, length: 0))
        XCTAssertEqual(document.blocks[1].markupRange, NSRange(location: 6, length: 5))
        XCTAssertEqual(document.blocks[1].contentRange, NSRange(location: 11, length: 0))
    }

    func testParsesIndentedTaskListItem() {
        let source = "  - [x] Done"
        let document = MarkdownParser().parse(source)

        XCTAssertEqual(document.blocks.map(\.kind), [.taskListItem(isCompleted: true)])
        XCTAssertEqual(document.blocks[0].markupRange, NSRange(location: 0, length: 8))
        XCTAssertEqual(document.blocks[0].contentRange, NSRange(location: 8, length: 4))
    }

    // MARK: - Table parsing

    // MARK: - Highlight spans

    func testParsesHighlightSpan() {
        let source = "Use ==marked text== here"
        let document = MarkdownParser().parse(source)

        let highlight = document.spans.first { $0.kind == .highlight }
        XCTAssertNotNil(highlight)
        XCTAssertEqual(highlight?.openingMarkupRange, NSRange(location: 4, length: 2))
        XCTAssertEqual(highlight?.contentRange, NSRange(location: 6, length: 11))
        XCTAssertEqual(highlight?.closingMarkupRange, NSRange(location: 17, length: 2))
    }

    func testDoesNotParseEscapedHighlight() {
        let source = #"\==not highlight=="#
        let document = MarkdownParser().parse(source)
        XCTAssertTrue(document.spans.allSatisfy { $0.kind != .highlight })
    }

    // MARK: - Footnotes

    func testParsesFootnoteReferenceSpan() {
        let source = "Here is a note[^1] and more text."
        let document = MarkdownParser().parse(source)

        let footnote = document.spans.first {
            if case .footnoteReference = $0.kind { return true }
            return false
        }
        XCTAssertNotNil(footnote)
        XCTAssertEqual(footnote?.sourceRange, NSRange(location: 14, length: 4))
    }

    func testParsesFootnoteDefinitionBlock() {
        let source = "[^1]: The footnote text."
        let document = MarkdownParser().parse(source)

        let definition = document.blocks.first { $0.kind == .footnoteDefinition }
        XCTAssertNotNil(definition)
        // The marker is exactly `[^1]:` (5 chars); the content (including the
        // separating space, trimmed downstream) is everything after it.
        XCTAssertEqual(definition?.markupRange, NSRange(location: 0, length: 5))
        XCTAssertEqual(definition?.contentRange, NSRange(location: 5, length: 19))
    }

    func testFootnoteDefinitionWithoutSpaceKeepsFirstContentCharacter() {
        // `[^x]:text` (no space): the marker must not swallow the leading `t`.
        let source = "[^x]:text"
        let document = MarkdownParser().parse(source)

        let definition = document.blocks.first { $0.kind == .footnoteDefinition }
        XCTAssertEqual(definition?.markupRange, NSRange(location: 0, length: 5))
        XCTAssertEqual(definition?.contentRange, NSRange(location: 5, length: 4))
        XCTAssertEqual(
            MarkdownFootnoteIndex.definitionsByLabel(in: document)["x"],
            "text"
        )
    }

    func testFootnoteDefinitionNotParsedAsParagraph() {
        let source = "[^note]: Content of footnote"
        let document = MarkdownParser().parse(source)
        XCTAssertFalse(document.blocks.contains { $0.kind == .paragraph })
    }

    // MARK: - Table parsing

    func testParsesSimpleTableWithHeaderAndDataRows() {
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        let document = MarkdownParser().parse(source)

        let tableKinds = document.blocks.filter {
            $0.kind == .tableHeaderRow || $0.kind == .tableSeparatorRow || $0.kind == .tableDataRow
        }.map(\.kind)

        XCTAssertEqual(tableKinds, [.tableHeaderRow, .tableSeparatorRow, .tableDataRow])
    }

    func testTableHeaderRowCoversFullLine() {
        let source = "| Name | Score |\n| ---- | ----- |\n| Alice | 10 |"
        let document = MarkdownParser().parse(source)
        let header = document.blocks.first { $0.kind == .tableHeaderRow }

        XCTAssertNotNil(header)
        XCTAssertEqual(header?.sourceRange, NSRange(location: 0, length: 16))
    }

    func testTableWithAlignmentColons() {
        let source = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| a | b | c |"
        let document = MarkdownParser().parse(source)

        let kinds = document.blocks.filter {
            [.tableHeaderRow, .tableSeparatorRow, .tableDataRow].contains($0.kind)
        }.map(\.kind)

        XCTAssertEqual(kinds, [.tableHeaderRow, .tableSeparatorRow, .tableDataRow])
    }

    func testTableWithMultipleDataRows() {
        let source = "| X |\n| - |\n| 1 |\n| 2 |\n| 3 |"
        let document = MarkdownParser().parse(source)

        let dataRowCount = document.blocks.filter { $0.kind == .tableDataRow }.count
        XCTAssertEqual(dataRowCount, 3)
    }

    func testPipeRowWithoutSeparatorIsNotATable() {
        let source = "| A | B |"
        let document = MarkdownParser().parse(source)

        XCTAssertTrue(document.blocks.allSatisfy {
            $0.kind != .tableHeaderRow && $0.kind != .tableSeparatorRow && $0.kind != .tableDataRow
        })
    }

    func testSeparatorRowIsExcludedFromSpanParsing() {
        let source = "| A | B |\n| --- | --- |\n| C | D |"
        let document = MarkdownParser().parse(source)
        let separatorBlock = document.blocks.first { $0.kind == .tableSeparatorRow }

        XCTAssertNotNil(separatorBlock)
        let spansInSeparator = document.spans.filter {
            NSIntersectionRange($0.sourceRange, separatorBlock!.sourceRange).length > 0
        }
        XCTAssertTrue(spansInSeparator.isEmpty)
    }
}
