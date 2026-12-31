import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSpellCheckExclusionTests: XCTestCase {
    private func parse(_ source: String) -> ParsedMarkdown {
        MarkdownParser().parse(source)
    }

    private func nsRange(of substring: String, in source: String) -> NSRange {
        let nsSource = source as NSString
        let range = nsSource.range(of: substring)
        XCTAssertNotEqual(range.location, NSNotFound, "substring \(substring) not found")
        return range
    }

    func testNormalProseHasNoExcludedRanges() {
        let document = parse("This is normal prose with no code at all.")
        XCTAssertEqual(MarkdownSpellCheckExclusion.ranges(in: document), [])
    }

    func testInlineCodeSpanIsExcluded() {
        let source = "Run `foo` here"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(
            ranges.contains(nsRange(of: "`foo`", in: source)),
            "expected inline code span range to be excluded; got \(ranges)"
        )
    }

    func testTableRowsAreExcluded() {
        let source = "Intro\n\n| Naem | Vlaue |\n| --- | --- |\n| teh | celll |\n\nAfter"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        func excluded(_ s: String) -> Bool {
            let r = nsRange(of: s, in: source)
            return ranges.contains { NSIntersectionRange($0, r).length == r.length }
        }
        XCTAssertTrue(excluded("| Naem | Vlaue |"), "header row should be excluded; got \(ranges)")
        XCTAssertTrue(excluded("| teh | celll |"), "data row should be excluded; got \(ranges)")
    }

    func testFencedCodeBlockIsExcluded() {
        let source = "```\nlet x = 1\n```"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        let blockRange = NSRange(location: 0, length: (source as NSString).length)
        XCTAssertTrue(
            ranges.contains(where: { NSEqualRanges($0, blockRange) }),
            "expected fenced code block range to be excluded; got \(ranges)"
        )
    }

    func testInlineMathIsExcluded() {
        let source = "Math: $x^2$"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(
            ranges.contains(nsRange(of: "$x^2$", in: source)),
            "expected inline math range to be excluded; got \(ranges)"
        )
    }

    private func covers(_ ranges: [NSRange], _ substring: String, in source: String) -> Bool {
        let r = nsRange(of: substring, in: source)
        return ranges.contains { NSIntersectionRange($0, r).length == r.length }
    }

    func testInlineHTMLTagSpansAreExcluded() {
        let source = "Press <kbd>cmdz</kbd> then a <samp>otput</samp> span."
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(covers(ranges, "<kbd>cmdz</kbd>", in: source), "kbd span should be excluded; got \(ranges)")
        XCTAssertTrue(covers(ranges, "<samp>otput</samp>", in: source), "samp span should be excluded; got \(ranges)")
    }

    func testHashtagWikilinkEmojiAndFootnoteRefAreExcluded() {
        let source = "Tag #teh and [[Paeg|laebl]] with :smile: and a ref[^x].\n\n[^x]: note"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(covers(ranges, "#teh", in: source), "hashtag should be excluded; got \(ranges)")
        XCTAssertTrue(covers(ranges, "[[Paeg|laebl]]", in: source), "wikilink should be excluded; got \(ranges)")
        XCTAssertTrue(covers(ranges, ":smile:", in: source), "emoji shortcode should be excluded; got \(ranges)")
        XCTAssertTrue(covers(ranges, "[^x]", in: source), "footnote reference should be excluded; got \(ranges)")
    }

    func testPathsAndReferenceKeysStayUncheckedWhileTheVisibleLabelRemainsProse() {
        let source = "See [teh docs](./trip.md) and [路线][qingshan].\r\n\r\n[qingshan]: hike.md"
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        XCTAssertFalse(covers(ranges, "teh docs", in: source))
        XCTAssertFalse(covers(ranges, "路线", in: source))
        XCTAssertTrue(covers(ranges, "./trip.md", in: source))
        XCTAssertTrue(covers(ranges, "qingshan", in: source))
        XCTAssertFalse(covers(ranges, "and", in: source))
    }

    func testBareUrlAutolinkIsExcluded() {
        let source = "Visit https://img.shields.io/badge/x.svg now"
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        XCTAssertTrue(
            ranges.contains(where: { NSIntersectionRange($0, nsRange(of: "shields", in: source)).length > 0 }),
            "expected a bare URL autolink to be excluded; got \(ranges)"
        )
    }

    func testBracketedLinkTextStaysCheckable() {
        // The visible prose text of a normal link must remain spell-checked.
        let source = "See [the documentation](https://example.com) now"
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        let textRange = nsRange(of: "the documentation", in: source)
        XCTAssertFalse(
            ranges.contains(where: { NSIntersectionRange($0, textRange).length > 0 }),
            "bracketed link text should not be excluded; got \(ranges)"
        )
    }

    func testInlineImageIsExcluded() {
        let source = "![License: Apache 2.0](https://img.shields.io/badge/x.svg)"
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        XCTAssertTrue(
            ranges.contains(where: { NSIntersectionRange($0, nsRange(of: "Apache", in: source)).length > 0 }),
            "expected an inline image span to be excluded; got \(ranges)"
        )
    }

    func testFrontMatterIsExcluded() {
        let source = "---\ntitle: Somethng\n---\n\nBody prose."
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        XCTAssertTrue(
            ranges.contains(where: { NSIntersectionRange($0, nsRange(of: "title", in: source)).length > 0 }),
            "expected front matter to be excluded; got \(ranges)"
        )
    }

    func testReferenceDefinitionIsExcluded() {
        let source = "[ref]: https://img.shields.io/badge/x.svg\n\nText."
        let ranges = MarkdownSpellCheckExclusion.ranges(in: parse(source))
        XCTAssertTrue(
            ranges.contains(where: { NSIntersectionRange($0, nsRange(of: "shields", in: source)).length > 0 }),
            "expected a reference definition to be excluded; got \(ranges)"
        )
    }

    func testMathBlockIsExcluded() {
        let source = "$$\nx\n$$"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        let blockRange = NSRange(location: 0, length: (source as NSString).length)
        XCTAssertTrue(
            ranges.contains(where: { NSEqualRanges($0, blockRange) }),
            "expected math block range to be excluded; got \(ranges)"
        )
    }

    func testIndentedCodeBlockIsExcluded() {
        let source = "Paragraph.\n\n    let x = 1\n"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(ranges.contains(where: { range in
            let substring = (source as NSString).substring(with: range)
            return substring.contains("let x = 1")
        }), "expected indented code block range to be excluded; got \(ranges)")
    }

    func testMixedContentIncludesAllExclusions() {
        let source = "Prose `code` and $m$ then\n\n```\nblock\n```\n\n$$\nbig\n$$"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        XCTAssertTrue(ranges.contains(nsRange(of: "`code`", in: source)))
        XCTAssertTrue(ranges.contains(nsRange(of: "$m$", in: source)))
        XCTAssertTrue(ranges.contains(where: { range in
            (source as NSString).substring(with: range).contains("block")
        }))
        XCTAssertTrue(ranges.contains(where: { range in
            (source as NSString).substring(with: range).contains("big")
        }))
    }

    func testRestrictedRangesMatchFullRangesInsideWindow() {
        let source = "Prose `code` then\n\n```\nblock\n```\n\nOutside $m$ prose"
        let document = parse(source)
        let restricted = nsRange(of: "```\nblock\n```", in: source)

        let fullIntersections = MarkdownSpellCheckExclusion.ranges(in: document).compactMap { range -> NSRange? in
            let intersection = NSIntersectionRange(range, restricted)
            return intersection.length > 0 ? intersection : nil
        }
        let restrictedRanges = MarkdownSpellCheckExclusion.ranges(
            in: document,
            restrictedTo: restricted,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks),
            sourceOrderedSpans: MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        )

        XCTAssertEqual(restrictedRanges, fullIntersections)
    }

    func testRestrictedBlockScanSortsBeforeEarlyExit() {
        let source = "```\nnear\n```\n\nProse in the middle.\n\n$$\nfar\n$$"
        let nearBlock = nsRange(of: "```\nnear\n```", in: source)
        let farBlock = nsRange(of: "$$\nfar\n$$", in: source)
        let document = ParsedMarkdown(
            source: source,
            blocks: [
                MarkdownBlock(kind: .mathBlock, sourceRange: farBlock, markupRange: nil, contentRange: farBlock),
                MarkdownBlock(
                    kind: .fencedCodeBlock(language: nil),
                    sourceRange: nearBlock,
                    markupRange: nil,
                    contentRange: nearBlock
                )
            ],
            spans: []
        )

        XCTAssertEqual(
            MarkdownSpellCheckExclusion.ranges(in: document, restrictedTo: nearBlock),
            [nearBlock]
        )
    }

    func testRestrictedSpanScanSortsBeforeEarlyExit() {
        let source = "Run `near` now.\n\nLater $far$ math."
        let nearSpan = nsRange(of: "`near`", in: source)
        let farSpan = nsRange(of: "$far$", in: source)
        let document = ParsedMarkdown(
            source: source,
            blocks: [],
            spans: [
                MarkdownSpan(
                    kind: .inlineMath,
                    sourceRange: farSpan,
                    openingMarkupRange: NSRange(location: farSpan.location, length: 1),
                    contentRange: NSRange(location: farSpan.location + 1, length: farSpan.length - 2),
                    closingMarkupRange: NSRange(location: NSMaxRange(farSpan) - 1, length: 1)
                ),
                MarkdownSpan(
                    kind: .code,
                    sourceRange: nearSpan,
                    openingMarkupRange: NSRange(location: nearSpan.location, length: 1),
                    contentRange: NSRange(location: nearSpan.location + 1, length: nearSpan.length - 2),
                    closingMarkupRange: NSRange(location: NSMaxRange(nearSpan) - 1, length: 1)
                )
            ]
        )

        XCTAssertEqual(
            MarkdownSpellCheckExclusion.ranges(in: document, restrictedTo: nearSpan),
            [nearSpan]
        )
    }

    func testRangesAreSortedByLocation() {
        let source = "a `c1` b `c2` d `c3` e"
        let document = parse(source)
        let ranges = MarkdownSpellCheckExclusion.ranges(in: document)
        let locations = ranges.map(\.location)
        XCTAssertEqual(locations, locations.sorted())
    }

    func testOverlappingBlockAndSpanExclusionsAreCoalesced() {
        let source = "```\nlet value = `not-prose`\n```"
        let document = parse(source)

        XCTAssertEqual(
            MarkdownSpellCheckExclusion.ranges(in: document),
            [NSRange(location: 0, length: (source as NSString).length)]
        )
    }

    func testOutOfBoundsParserRangesAreClampedToSourceLength() {
        let source = "Prose `code`"
        let sourceLength = (source as NSString).length
        let document = ParsedMarkdown(
            source: source,
            blocks: [
                MarkdownBlock(
                    kind: .fencedCodeBlock(language: nil),
                    sourceRange: NSRange(location: 6, length: 200),
                    markupRange: nil,
                    contentRange: NSRange(location: 6, length: 200)
                ),
            ],
            spans: [
                MarkdownSpan(
                    kind: .code,
                    sourceRange: NSRange(location: sourceLength + 10, length: 5),
                    openingMarkupRange: NSRange(location: sourceLength + 10, length: 1),
                    contentRange: NSRange(location: sourceLength + 11, length: 3),
                    closingMarkupRange: NSRange(location: sourceLength + 14, length: 1)
                ),
            ]
        )

        XCTAssertEqual(
            MarkdownSpellCheckExclusion.ranges(in: document),
            [NSRange(location: 6, length: sourceLength - 6)]
        )
    }

    func testInvalidAndEmptyParserRangesAreIgnored() {
        let source = "`code`"
        let sourceLength = (source as NSString).length
        let document = ParsedMarkdown(
            source: source,
            blocks: [
                MarkdownBlock(
                    kind: .mathBlock,
                    sourceRange: NSRange(location: NSNotFound, length: 4),
                    markupRange: nil,
                    contentRange: NSRange(location: NSNotFound, length: 4)
                ),
                MarkdownBlock(
                    kind: .indentedCodeBlock,
                    sourceRange: NSRange(location: sourceLength, length: 0),
                    markupRange: nil,
                    contentRange: NSRange(location: sourceLength, length: 0)
                ),
            ],
            spans: []
        )

        XCTAssertEqual(MarkdownSpellCheckExclusion.ranges(in: document), [])
    }

    func testRendererPassesSourceOrderedRangesToSpellCheckExclusions() throws {
        let renderer = try String(
            contentsOf: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/MarkdownRender/MarkdownAttributeRenderer.swift"),
            encoding: .utf8
        )
        let spellCheck = try String(
            contentsOf: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/MarkdownRender/MarkdownAttributeRenderer+SpellCheck.swift"),
            encoding: .utf8
        )
        let exclusion = try String(
            contentsOf: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Sources/MarkdownRender/MarkdownSpellCheckExclusion.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(renderer.contains("sourceOrderedBlocks: sourceOrderedBlocks"))
        XCTAssertTrue(renderer.contains("sourceOrderedSpans: orderedSpans"))
        XCTAssertTrue(spellCheck.contains("sourceOrderedSpans: sourceOrderedSpans"))
        XCTAssertTrue(exclusion.contains("if span.sourceRange.location > NSMaxRange(restrictedTo) { break }"))
    }
}
