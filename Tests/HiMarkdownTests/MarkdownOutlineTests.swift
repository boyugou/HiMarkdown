import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownOutlineTests: XCTestCase {
    private func numbers(_ text: String) -> [String] {
        MarkdownOutline.sectionNumbers(for: MarkdownOutline.items(for: text))
    }

    func testSectionNumbersNestAndIncrementSiblings() {
        XCTAssertEqual(
            numbers("# A\n## B\n## C\n### D\n# E"),
            ["1", "1.1", "1.2", "1.2.1", "2"]
        )
    }

    func testSectionNumbersAreRelativeWhenDocumentStartsDeep() {
        // A document that opens at ## still starts at "1", not "0.1".
        XCTAssertEqual(numbers("## A\n### B\n## C"), ["1", "1.1", "2"])
    }

    func testSectionNumbersTreatALevelJumpAsAChild() {
        // # straight to ### numbers the deeper heading as a child, no gap.
        XCTAssertEqual(numbers("# A\n### B\n# C"), ["1", "1.1", "2"])
    }

    func testSectionNumbersEmptyForNoHeadings() {
        XCTAssertTrue(MarkdownOutline.sectionNumbers(for: []).isEmpty)
    }

    func testEmptyTextProducesNoItems() {
        XCTAssertTrue(MarkdownOutline.items(for: "").isEmpty)
    }

    func testTextWithoutHeadingsProducesNoItems() {
        let text = "Just a paragraph.\n\nAnother paragraph."
        XCTAssertTrue(MarkdownOutline.items(for: text).isEmpty)
    }

    func testFilterEmptyQueryReturnsAll() {
        let items = MarkdownOutline.items(for: "# Alpha\n## Beta\n### Gamma")
        XCTAssertEqual(MarkdownOutline.filter(items, query: "  ").count, items.count)
    }

    // MARK: - adjacentHeading (shared by the jump-to-heading commands and the VoiceOver rotor)

    func testAdjacentHeadingForwardFindsTheNextOneAfterTheAnchor() {
        let items = MarkdownOutline.items(for: "# Alpha\n\n## Beta\n\n### Gamma")
        let beta = items[1]
        let target = MarkdownOutline.adjacentHeading(
            in: items,
            anchorLocation: items[0].sourceRange.location,
            forward: true
        )
        XCTAssertEqual(target, beta)
    }

    func testAdjacentHeadingBackwardFindsTheLastOneBeforeTheAnchor() {
        let items = MarkdownOutline.items(for: "# Alpha\n\n## Beta\n\n### Gamma")
        let beta = items[1]
        let target = MarkdownOutline.adjacentHeading(
            in: items,
            anchorLocation: items[2].sourceRange.location,
            forward: false
        )
        XCTAssertEqual(target, beta)
    }

    func testAdjacentHeadingForwardAtTheLastHeadingReturnsNil() {
        let items = MarkdownOutline.items(for: "# Alpha\n\n## Beta")
        let target = MarkdownOutline.adjacentHeading(
            in: items,
            anchorLocation: items[1].sourceRange.location,
            forward: true
        )
        XCTAssertNil(target)
    }

    func testAdjacentHeadingBackwardAtTheFirstHeadingReturnsNil() {
        let items = MarkdownOutline.items(for: "# Alpha\n\n## Beta")
        let target = MarkdownOutline.adjacentHeading(
            in: items,
            anchorLocation: items[0].sourceRange.location,
            forward: false
        )
        XCTAssertNil(target)
    }

    func testAdjacentHeadingWithNoItemsReturnsNil() {
        XCTAssertNil(MarkdownOutline.adjacentHeading(in: [], anchorLocation: 0, forward: true))
    }

    // MARK: - linkItems / adjacentLink (shared by the VoiceOver link rotor)

    private func linkItems(_ text: String) -> [MarkdownLinkItem] {
        MarkdownOutline.linkItems(in: MarkdownParser().parse(text))
    }

    func testLinkItemsEmptyForDocumentWithoutLinks() {
        XCTAssertTrue(linkItems("# Heading\n\nJust prose, no links at all.").isEmpty)
    }

    func testLinkItemsCollectsInlineLinksInSourceOrderWithVisibleTextLabels() {
        let items = linkItems("See [Alpha](https://a.example) then [Beta](https://b.example).")
        XCTAssertEqual(items.map(\.label), ["Alpha", "Beta"])
        XCTAssertLessThan(items[0].sourceRange.location, items[1].sourceRange.location)
    }

    func testLinkItemsIncludesReferenceLinksAndAutolinks() {
        // Every link kind lowers to a `.link` span: inline, reference-style,
        // angle-bracket URI/email autolinks, and a bare URL.
        let items = linkItems("""
        [ref][r], <https://auto.example>, https://bare.example, and <a@b.example>.

        [r]: https://ref.example
        """)
        XCTAssertEqual(
            items.map(\.label),
            ["ref", "https://auto.example", "https://bare.example", "a@b.example"]
        )
    }

    func testLinkItemsIncludesLinkNestedInsideEmphasis() {
        // A link inside `**…**` is dropped from the deduped span list by
        // containment yet still renders and activates as a link, so the rotor
        // must find it too.
        let items = linkItems("Text **[boldlink](https://n.example)** more.")
        XCTAssertTrue(items.contains { $0.label == "boldlink" })
    }

    func testLinkItemsExcludesWikilinks() {
        // Wikilinks resolve to a sibling file, not a URL — a different
        // navigation concept, not a link-rotor target.
        let items = linkItems("A [[SomePage]] and a real [x](https://y.example).")
        XCTAssertEqual(items.map(\.label), ["x"])
    }

    func testAdjacentLinkForwardFindsTheNextOneAfterTheAnchor() {
        let items = linkItems("[A](https://a.example) and [B](https://b.example) and [C](https://c.example)")
        let target = MarkdownOutline.adjacentLink(
            in: items,
            anchorLocation: items[0].sourceRange.location,
            forward: true
        )
        XCTAssertEqual(target, items[1])
    }

    func testAdjacentLinkBackwardFindsTheLastOneBeforeTheAnchor() {
        let items = linkItems("[A](https://a.example) and [B](https://b.example) and [C](https://c.example)")
        let target = MarkdownOutline.adjacentLink(
            in: items,
            anchorLocation: items[2].sourceRange.location,
            forward: false
        )
        XCTAssertEqual(target, items[1])
    }

    func testAdjacentLinkForwardAtTheLastLinkReturnsNil() {
        let items = linkItems("[A](https://a.example) and [B](https://b.example)")
        let target = MarkdownOutline.adjacentLink(
            in: items,
            anchorLocation: items[1].sourceRange.location,
            forward: true
        )
        XCTAssertNil(target)
    }

    func testAdjacentLinkBackwardAtTheFirstLinkReturnsNil() {
        let items = linkItems("[A](https://a.example) and [B](https://b.example)")
        let target = MarkdownOutline.adjacentLink(
            in: items,
            anchorLocation: items[0].sourceRange.location,
            forward: false
        )
        XCTAssertNil(target)
    }

    func testAdjacentLinkForwardFromDocumentStartFindsTheFirstLink() {
        let items = linkItems("Intro [A](https://a.example) and [B](https://b.example)")
        let target = MarkdownOutline.adjacentLink(in: items, anchorLocation: 0, forward: true)
        XCTAssertEqual(target, items[0])
    }

    func testAdjacentLinkBetweenAdjacentLinksLandsOnTheSecond() {
        // Back-to-back links (no gap) still resolve to two distinct targets.
        let items = linkItems("[A](https://a.example)[B](https://b.example)")
        XCTAssertEqual(items.map(\.label), ["A", "B"])
        let insideFirst = items[0].sourceRange.location + 1
        XCTAssertEqual(MarkdownOutline.adjacentLink(in: items, anchorLocation: insideFirst, forward: true), items[1])
    }

    func testAdjacentLinkWithNoItemsReturnsNil() {
        XCTAssertNil(MarkdownOutline.adjacentLink(in: [], anchorLocation: 0, forward: true))
        XCTAssertNil(MarkdownOutline.adjacentLink(in: [], anchorLocation: 100, forward: false))
    }

    func testFilterMatchesTitleCaseInsensitively() {
        let items = MarkdownOutline.items(for: "# Introduction\n## Setup Guide\n## Summary")
        XCTAssertEqual(MarkdownOutline.filter(items, query: "set").map(\.title), ["Setup Guide"])
        XCTAssertEqual(MarkdownOutline.filter(items, query: "S").count, 2)
    }

    func testFilterNoMatchReturnsEmpty() {
        let items = MarkdownOutline.items(for: "# Alpha\n## Beta")
        XCTAssertTrue(MarkdownOutline.filter(items, query: "zzz").isEmpty)
    }

    func testFilterDiacriticInsensitive() {
        let items = MarkdownOutline.items(for: "# Café Menu")
        XCTAssertEqual(MarkdownOutline.filter(items, query: "cafe").count, 1)
    }

    func testMatchRangeLocatesQueryForHighlighting() {
        let title = "Setup Guide"
        let range = MarkdownOutline.matchRange(in: title, query: "guide")
        XCTAssertNotNil(range)
        XCTAssertEqual(range.map { String(title[$0]) }, "Guide")  // case-insensitive, original casing
    }

    func testMatchRangeIsDiacriticInsensitiveAndNilForNoMatch() {
        let title = "Café Menu"
        XCTAssertEqual(MarkdownOutline.matchRange(in: title, query: "cafe").map { String(title[$0]) }, "Café")
        XCTAssertNil(MarkdownOutline.matchRange(in: title, query: "zzz"))
        XCTAssertNil(MarkdownOutline.matchRange(in: title, query: "   "))
    }

    func testAtxHeadingsAreExtractedWithLevelsAndTitles() {
        let text = "# H1\n\n## H2\n\n### H3"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items.map(\.level), [1, 2, 3])
        XCTAssertEqual(items.map(\.title), ["H1", "H2", "H3"])
    }

    func testHeadingTitleStripsAtxMarkup() {
        let text = "### Foo"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.title, "Foo")
        XCTAssertEqual(items.first?.level, 3)
    }

    func testItemIdentityIsStableAcrossEquivalentOutlineScans() {
        let text = "# Alpha\n\n## Beta\n"

        let first = MarkdownOutline.items(for: text)
        let second = MarkdownOutline.items(for: text)

        XCTAssertEqual(first.map(\.id), second.map(\.id))
    }

    func testHeadingTitleStripsInlineMarkup() {
        let items = MarkdownOutline.items(for: "# Project **v2** Plan")
        XCTAssertEqual(items.first?.title, "Project v2 Plan")
    }

    func testHeadingTitleKeepsCharactersThatOnlyLookLikeMarkup() {
        let titles = [
            ("snake_case_name", "snake_case_name"),
            ("5 * 3 = 15", "5 * 3 = 15"),
            ("`__init__` method", "__init__ method"),
            ("**[Guide](a.md)** and *more*", "Guide and more"),
            ("Price \\*2\\*", "Price *2*"),
            ("a ~ b [draft]", "a ~ b [draft]"),
            ("- not a list", "- not a list"),
            ("![Map](m.png) key", "Map key"),
            ("~~old~~ ==new==", "old new")
        ]
        for (source, title) in titles {
            XCTAssertEqual(MarkdownOutline.items(for: "# \(source)\n").map(\.title), [title])
        }
    }

    func testHeadingTitleStripsLinkAndCodeMarkup() {
        let items = MarkdownOutline.items(for: "## See [docs](https://e.com) for `setup`")
        XCTAssertEqual(items.first?.title, "See docs for setup")
    }

    func testHeadingTitleStripsClosingAtxMarkup() {
        let text = "## Foo ##"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.first?.title, "Foo")
    }

    func testLiteralHTMLDoesNotSupplyOutlineOrSuggestedDocumentName() {
        let text = "<!--\nHidden\n===\n-->\r\n<div>\n# Hidden too\n</div>\n\nVisible\n===\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.map(\.title), ["Visible"])
        XCTAssertEqual(MarkdownOutline.firstTitledItem(for: text), items.first)
        XCTAssertEqual(items.first?.sourceRange, (text as NSString).range(of: "Visible\n==="))
    }

    func testUnclosedCommentAndFencedHTMLDoNotSwallowLaterHeadings() {
        let text = "```html\n<!--\n```\n# First\n<!--\n# Last"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), ["First", "Last"])
    }

    func testOutlineSharesHeadingRulesForBOMTabAndLiteralHash() {
        let items = MarkdownOutline.items(for: "\u{FEFF}# 标题 🪶\n##\tC#\n### Title ###")
        XCTAssertEqual(items.map(\.title), ["标题 🪶", "C#", "Title"])
    }

    func testSetextH1IsRecognized() {
        let text = "Title\n===\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.level, 1)
        XCTAssertEqual(items.first?.title, "Title")
    }

    func testSetextH2IsRecognized() {
        let text = "Subtitle\n---\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.level, 2)
        XCTAssertEqual(items.first?.title, "Subtitle")
    }

    func testListItemFollowedByEmptyBulletIsNotASetextHeading() {
        // An empty trailing `- ` bullet trims to "-", which must NOT be read as a
        // setext H2 underline that promotes the preceding list item to a heading.
        // The block parser treats both lines as list items, so the outline must
        // list no headings here.
        let text = "# Heading One\n\n- first item\n- second item\n- third item\n- \n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.map(\.title), ["Heading One"])
    }

    func testSingleDashUnderlineIsNotSetext() {
        // A lone `-` under a paragraph is an empty bullet to this parser, not a
        // setext underline; the paragraph must not become a heading.
        let text = "Just a paragraph\n-\n"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), [])
    }

    func testTwoDashUnderlineUnderParagraphIsSetextH2() {
        // A run of 2+ dashes under a paragraph is a real setext H2 underline.
        let items = MarkdownOutline.items(for: "Real Subtitle\n--\n")
        XCTAssertEqual(items.map(\.title), ["Real Subtitle"])
        XCTAssertEqual(items.first?.level, 2)
    }

    func testDashUnderlineAfterListItemIsNotSetext() {
        // The content of a setext heading must be a paragraph; a list item under
        // a dash run cannot become a heading.
        let text = "- a list item\n---\n"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), [])
    }

    func testYAMLFrontMatterDoesNotLeakPhantomSetextHeading() {
        // The closing `---` of YAML front matter must not be read as a setext
        // underline that turns the last metadata line into a phantom heading.
        let text = "---\ntitle: My Doc\nauthor: me\n---\n\n# Real Heading\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.map(\.title), ["Real Heading"])
        XCTAssertEqual(items.first?.level, 1)
        // The one heading's range points at the real heading, not into metadata.
        XCTAssertEqual(items.first?.sourceRange.location, (text as NSString).range(of: "# Real Heading").location)
    }

    func testTOMLFrontMatterIsSkipped() {
        let text = "+++\ntitle = \"Doc\"\n+++\n\n# Heading\n"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), ["Heading"])
    }

    func testDisplayMathBlockDoesNotLeakPhantomSetextHeading() {
        // A bare `=` on its own line inside a `$$` block — here the matrix
        // multiplication sign between two `\begin{pmatrix}` factors — is a
        // setext H1 underline pattern (`\end{pmatrix}` followed by `=`). The
        // math block is opaque, so no heading may be injected.
        let text = """
        # Math

        $$
        \\begin{pmatrix}
        a & b
        \\end{pmatrix}
        =
        \\begin{pmatrix}
        x
        \\end{pmatrix}
        $$

        ## After
        """
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), ["Math", "After"])
    }

    func testDashLineInsideDisplayMathIsNotSetextH2() {
        // A `---` line inside a `$$` block must not underline the preceding
        // math line into a phantom H2.
        let text = "# Title\n\n$$\na = b \\\\\n---\nc = d\n$$\n\n## Tail\n"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), ["Title", "Tail"])
    }

    func testSingleLineDisplayMathIsNotAHeadingAndKeepsScanningHeadings() {
        // A self-contained `$$…$$` equation toggles no block; headings before
        // and after it are still found.
        let text = "# Before\n\n$$E = mc^2$$\n\n## After\n"
        XCTAssertEqual(MarkdownOutline.items(for: text).map(\.title), ["Before", "After"])
    }

    func testSourceRangesPointToHeadingStarts() {
        let text = "# One\n\n## Two\n\n### Three\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.count, 3)
        let nsText = text as NSString
        for item in items {
            let snippet = nsText.substring(with: NSRange(location: item.sourceRange.location, length: 1))
            XCTAssertEqual(snippet, "#", "Heading source range should start at '#' for \(item.title)")
        }
    }

    func testItemsAreInSourceOrder() {
        let text = "## Second-level first\n\n# Top-level second\n\n### Deeper third\n"
        let items = MarkdownOutline.items(for: text)
        XCTAssertEqual(items.map(\.title), ["Second-level first", "Top-level second", "Deeper third"])
        XCTAssertEqual(items.map(\.level), [2, 1, 3])
        let locations = items.map(\.sourceRange.location)
        XCTAssertEqual(locations, locations.sorted())
    }

    func testHeadingNavigationUsesTextVersionedOutlineCache() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+NavigationCommands.swift")
        let previousBody = try functionBody(named: "jumpToPreviousHeading", in: source)
        let nextBody = try functionBody(named: "jumpToNextHeading", in: source)

        XCTAssertTrue(source.contains("if let items = cachedOutlineItems, cachedOutlineTextVersion == textVersion"))
        XCTAssertTrue(source.contains("cachedOutlineItems = items"))
        XCTAssertTrue(previousBody.contains("let items = currentOutlineItemsForNavigation()"))
        XCTAssertTrue(nextBody.contains("let items = currentOutlineItemsForNavigation()"))
        XCTAssertFalse(previousBody.contains("MarkdownOutline.items(for: textView.string)"))
        XCTAssertFalse(nextBody.contains("MarkdownOutline.items(for: textView.string)"))
    }

    private func functionBody(named name: String, in source: String) throws -> String {
        guard let nameRange = source.range(of: "func \(name)") else {
            throw XCTSkip("Missing function \(name)")
        }
        guard let openBrace = source[nameRange.lowerBound...].firstIndex(of: "{") else {
            throw XCTSkip("Missing opening brace for \(name)")
        }

        var depth = 0
        var index = openBrace
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[openBrace...index])
                }
            }
            index = source.index(after: index)
        }

        throw XCTSkip("Missing closing brace for \(name)")
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
