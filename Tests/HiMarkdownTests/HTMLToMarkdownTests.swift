import MarkdownExport
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class HTMLToMarkdownTests: XCTestCase {
    func testLooseOrderedTaskCheckboxesSurviveHTMLImport() {
        let html = """
        <ol start="7"><li><p><input type="checkbox" checked> <strong>One</strong></p></li>
        <li><p><input type="checkbox"> Two</p></li></ol>
        """
        XCTAssertEqual(HTMLToMarkdown.convert(html), "7. [x] **One**\n8. [ ] Two")
    }

    func testHeadingWithInlineEmphasis() {
        XCTAssertEqual(HTMLToMarkdown.convert("<h1>Hi <em>There</em></h1>"), "# Hi *There*")
    }

    func testDocumentAndBodyWrappersPreserveTheTableRepresentation() throws {
        let body = "<body><table><tr><th>Route</th></tr><tr><td><b>Pier</b></td></tr></table></body>"
        for html in [body, "<!doctype html><html><head><title>Field report</title>" + body + "</html>"] {
            let fragment = try XCTUnwrap(HTMLToMarkdown.convertFragment(html))
            XCTAssertTrue(fragment.containsTable)
            XCTAssertEqual(fragment.markdown, "| Route |\n| --- |\n| **Pier** |")
        }
    }

    func testDocumentAllowsImplicitEndOfHeadBeforeBodyContent() {
        XCTAssertEqual(HTMLToMarkdown.convert("<html><head><title>Page title</title><h1>Heading</h1>"), "# Heading")
        XCTAssertEqual(HTMLToMarkdown.convert("<html><head><title>Page title</title>Body text"), "Body text")
        XCTAssertEqual(HTMLToMarkdown.convert("<html><head><title>Page title</title><hr><p>Body</p>"), "---\n\nBody")
        XCTAssertNil(HTMLToMarkdown.convert("<html><head><title>Page title</title></head><body></body></html>"))
    }

    func testDocumentTitleTreatsAngleBracketsAndClosingTagPrefixesAsText() {
        let html = "<html><head><title>Progress < 50% </titleish> draft</TITLE ><body><h1>Keep</h1></body></html>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "# Keep")
        let qualified = "<html><head><x:title>Metadata</x:title><body><h1>Keep</h1></body></html>"
        XCTAssertEqual(HTMLToMarkdown.convert(qualified), "# Keep")
    }

    func testPointyBracketLinkDestinationPercentEncodesEmbeddedAngles() {
        // A URL that needs the `<...>` form (here, an embedded space) and also
        // carries a `>` must percent-encode the angle bracket: a CommonMark
        // pointy-bracket destination ends at the first unescaped `>`, so emitting
        // it raw would split the URL when the editor re-parses its own output.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><a href=\"https://x.com/a b?q=1&gt;2\">link</a></p>"),
            "[link](<https://x.com/a b?q=1%3E2>)"
        )
    }

    func testParagraphWithStrongAndLink() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <strong>bold</strong> and a <a href=\"https://x.com\">link</a>.</p>"),
            "Some **bold** and a [link](https://x.com)."
        )
    }

    func testNestedUnorderedListIndentsChildItems() {
        let html = "<ul><li>One</li><li>Two<ul><li>Two-a</li><li>Two-b</li></ul></li></ul>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "- One\n- Two\n  - Two-a\n  - Two-b")
    }

    func testOrderedListHonorsStartAttribute() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<ol start=\"3\"><li>Third</li><li>Fourth</li></ol>"),
            "3. Third\n4. Fourth"
        )
    }

    func testBlockquoteWithMultipleParagraphs() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<blockquote><p>one</p><p>two</p></blockquote>"),
            "> one\n>\n> two"
        )
    }

    func testPreCodeBlockKeepsLanguageAndRawText() {
        let html = "<pre spellcheck=\"false\"><code class=\"language-swift\">let x = 1\nprint(x)</code></pre>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "```swift\nlet x = 1\nprint(x)\n```")
    }

    func testInlineCodeAndEntitiesAreDecoded() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Use <code spellcheck=\"false\">a &lt; b</code> &amp; done&hellip;</p>"),
            "Use `a < b` & done…"
        )
    }

    func testImageBecomesMarkdownImage() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><img src=\"https://x.com/a.png\" alt=\"Alt text\"></p>"),
            "![Alt text](https://x.com/a.png)"
        )
    }

    func testPreCodeBlockWithTripleBacktickLineWidensFence() {
        // A ``` line inside the code must not close the block early, so the
        // fence widens past the longest backtick run in the body.
        let html = "<pre><code>before\n```\nafter</code></pre>"
        guard let md = HTMLToMarkdown.convert(html) else { return XCTFail("convert returned nil") }
        XCTAssertEqual(md, "````\nbefore\n```\nafter\n````", md)
        // Re-parsing keeps it as one code block (the trailing text stays inside).
        let blocks = MarkdownParser().parse(md).blocks
        XCTAssertTrue(
            blocks.contains { if case .fencedCodeBlock = $0.kind { true } else { false } },
            "\(blocks.map(\.kind))"
        )
    }

    func testImageAltWithClosingBracketIsEscaped() {
        // A `]` in alt would otherwise close the image label early.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><img src=\"x.png\" alt=\"a]b\"></p>"),
            #"![a\]b](x.png)"#
        )
    }

    func testLineBreakBecomesHardBreak() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>Line one<br>Line two</p>"), "Line one  \nLine two")
    }

    func testStrikethroughAndHighlight() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><del>gone</del> and <mark>hl</mark></p>"),
            "~~gone~~ and ==hl=="
        )
    }

    func testScriptAndStyleSubtreesAreDropped() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Keep</p><script>var bad=1;</script><p>This</p>"),
            "Keep\n\nThis"
        )
    }

    func testHorizontalRuleBetweenBlocks() {
        XCTAssertEqual(HTMLToMarkdown.convert("<h2>Sec</h2><hr><p>After</p>"), "## Sec\n\n---\n\nAfter")
    }

    func testCollapsesWhitespaceAndNonBreakingSpace() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>a   b\n  c&nbsp;d</p>"), "a b c d")
    }

    func testPlainTextWithoutTagsReturnsNil() {
        XCTAssertNil(HTMLToMarkdown.convert("just text no markup"))
    }

    func testInlineCodeContainingBacktickUsesLongerFence() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p><code spellcheck=\"false\">a`b</code></p>"), "`` a`b ``")
    }

    func testNumericCharacterReferences() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>&#65;&#x42;C</p>"), "ABC")
    }

    func testAnchorWithoutHrefKeepsText() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p><a>bare</a> text</p>"), "bare text")
    }

    func testUnknownInlineWrapperIsTransparent() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>x <span style=\"color:red\">y</span> z</p>"),
            "x y z"
        )
    }

    func testMalformedUnclosedTagsStillConvert() {
        XCTAssertEqual(HTMLToMarkdown.convert("<ul><li>a<li>b"), "- a\n- b")
    }

    func testTableWithHeaderAndBodyBecomesPipeTable() {
        let html = "<table><thead><tr><th>Name</th><th>Age</th></tr></thead>"
            + "<tbody><tr><td>Al</td><td>30</td></tr><tr><td>Bo</td><td>25</td></tr></tbody></table>"
        XCTAssertEqual(
            HTMLToMarkdown.convert(html),
            "| Name | Age |\n| --- | --- |\n| Al | 30 |\n| Bo | 25 |"
        )
    }

    func testTableColumnAlignmentFromAttributeAndStyle() {
        let html = "<table><tr><th align=\"left\">L</th><th style=\"text-align:center\">C</th>"
            + "<th align=\"right\">R</th></tr><tr><td>1</td><td>2</td><td>3</td></tr></table>"
        XCTAssertEqual(
            HTMLToMarkdown.convert(html),
            "| L | C | R |\n| :--- | :---: | ---: |\n| 1 | 2 | 3 |"
        )
    }

    func testHeaderlessTableUsesFirstRowAsHeader() {
        let html = "<table><tr><td>a</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "| a | b |\n| --- | --- |\n| c | d |")
    }

    func testTableCellEscapesPipesAndKeepsInlineMarkup() {
        let html = "<table><tr><th>X</th></tr><tr><td>a <strong>b</strong> | c</td></tr></table>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "| X |\n| --- |\n| a **b** \\| c |")
    }

    func testTableCellWithBlockChildrenKeepsWordsSeparated() {
        // A cell holding block content can't keep its structure in a one-line
        // pipe table, but flattening must not merge words: "a"+"b" -> "a b".
        let html = "<table><tr><th>H</th></tr><tr><td><p>a</p><p>b</p></td></tr></table>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "| H |\n| --- |\n| a b |")
    }

    func testTableCellWithListItemsKeepsWordsSeparated() {
        let html = "<table><tr><th>H</th></tr><tr><td><ul><li>x</li><li>y</li></ul></td></tr></table>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "| H |\n| --- |\n| x y |")
    }

    func testDefinitionListBecomesMarkdownDefinitionSyntax() {
        let html = "<dl><dt>Term</dt><dd>Definition</dd></dl>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "Term\n: Definition")
    }

    func testDefinitionListWithMultipleTermsAndDefinitions() {
        let html = "<dl><dt>A</dt><dd>a1</dd><dd>a2</dd><dt>B</dt><dd>b1</dd></dl>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "A\n: a1\n: a2\nB\n: b1")
    }

    func testSuperscriptAndSubscriptUseShorthand() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>x<sup>2</sup></p>"), "x^2^")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>H<sub>2</sub>O</p>"), "H~2~O")
    }

    func testSuperscriptWithComplexContentFallsBackToHTMLTag() {
        // Shorthand `^…^` cannot hold whitespace, so multi-token content falls
        // back to the inline HTML form the native parser still preserves.
        XCTAssertEqual(HTMLToMarkdown.convert("<p>x<sup>n + 1</sup></p>"), "x<sup>n + 1</sup>")
    }

    func testInlineHTMLAllowListTagsRoundTrip() {
        // `<kbd>`, `<u>`, `<ins>`, `<samp>` are on the parser's inline-HTML
        // allow-list, so the converter preserves them as raw HTML rather than
        // discarding the styling.
        XCTAssertEqual(HTMLToMarkdown.convert("<p>Press <kbd>S</kbd></p>"), "Press <kbd>S</kbd>")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>see <u>under</u> me</p>"), "see <u>under</u> me")
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><ins>added</ins> <samp>out</samp></p>"),
            "<ins>added</ins> <samp>out</samp>"
        )
    }

    func testRubyAnnotationRoundTrips() {
        // `<ruby>BASE<rt>READING</rt></ruby>` is preserved in the form the
        // native parser recognizes; `<rp>` fallback parens are dropped.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><ruby>漢<rt>かん</rt></ruby></p>"),
            "<ruby>漢<rt>かん</rt></ruby>"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<ruby>東京<rp>(</rp><rt>とうきょう</rt><rp>)</rp></ruby>"),
            "<ruby>東京<rt>とうきょう</rt></ruby>"
        )
    }

    func testRubyWithoutReadingFallsBackToBaseText() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p><ruby>漢</ruby></p>"), "漢")
    }

    func testLinkAndImageTitlesAreRoundTripped() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<a href=\"u\" title=\"hover\">x</a>"),
            "[x](u \"hover\")"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><img src=\"a.png\" alt=\"alt\" title=\"hover\"></p>"),
            "![alt](a.png \"hover\")"
        )
    }

    func testLinkTitleSwitchesDelimiterWhenContentHasDoubleQuote() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<a href=\"u\" title=\"say &quot;hi&quot;\">x</a>"),
            "[x](u 'say \"hi\"')"
        )
    }

    func testInlineStyleFontWeightBecomesStrong() {
        // Google Docs / Notion / many web apps emit weight via inline CSS
        // rather than <strong>; the converter recognises both forms.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <span style=\"font-weight:bold\">bold</span> text</p>"),
            "Some **bold** text"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <span style=\"font-weight:700\">bold</span> text</p>"),
            "Some **bold** text"
        )
    }

    func testInlineStyleFontWeightNormalIsNotBolded() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <span style=\"font-weight:400\">norm</span> text</p>"),
            "Some norm text"
        )
    }

    func testInlineStyleFontStyleItalicAndUnderline() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <span style=\"font-style:italic\">italic</span> text</p>"),
            "Some *italic* text"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Some <span style=\"text-decoration:underline\">under</span> text</p>"),
            "Some <u>under</u> text"
        )
    }

    func testInlineStyleCombinesBoldAndItalic() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<span style=\"font-weight:bold; font-style:italic\">both</span>"),
            "***both***"
        )
    }

    func testBlockLevelParagraphStyleEmphasizesContent() {
        // Google Docs commonly emits headings/strong text as styled `<p>`
        // elements rather than `<strong>` or `<h1>`.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p style=\"font-weight:bold\">heading-like</p>"),
            "**heading-like**"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p style=\"font-style:italic\">caption</p>"),
            "*caption*"
        )
    }

    func testBlockLevelStyleSkipsMultiParagraphContainers() {
        // A `<div>` wrapping several paragraphs is not wrapped, since
        // emphasizing the whole multi-paragraph run is rarely the intent.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<div style=\"font-weight:bold\"><p>One</p><p>Two</p></div>"),
            "One\n\nTwo"
        )
    }

    func testInlineStyleStrikethroughViaTextDecoration() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>The <span style=\"text-decoration:line-through\">old</span> way</p>"),
            "The ~~old~~ way"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><span style=\"text-decoration-line:line-through\">x</span></p>"),
            "~~x~~"
        )
    }

    func testInlineStyleHighlightViaBackgroundColor() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>This is <span style=\"background-color:yellow\">important</span> text</p>"),
            "This is ==important== text"
        )
    }

    func testInlineStyleSkipsTransparentOrWhiteBackground() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><span style=\"background-color:transparent\">x</span></p>"),
            "x"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><span style=\"background-color:white\">x</span></p>"),
            "x"
        )
    }

    func testInlineStyleTextDecorationNoneAddsNothing() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><span style=\"text-decoration:none\">x</span></p>"),
            "x"
        )
    }

    func testCiteAndVarRenderAsItalicByConvention() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>From <cite>The Book</cite> by author.</p>"),
            "From *The Book* by author."
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>x = <var>n</var> + 1</p>"),
            "x = *n* + 1"
        )
    }

    func testInlineQuoteWrapsInDoubleQuotes() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>He said <q>hello</q></p>"),
            "He said \"hello\""
        )
    }

    func testInlineStyleColorAloneAddsNoFormatting() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<span style=\"color:red\">colored</span>"),
            "colored"
        )
    }

    func testFigureSeparatesImageAndCaption() {
        let html = "<figure><img src=\"a.png\" alt=\"alt\"><figcaption>The caption</figcaption></figure>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "![alt](a.png)\n\nThe caption")
    }

    func testDetailsSeparatesSummaryFromBody() {
        let html = "<details><summary>Click me</summary><p>Hidden content</p></details>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "Click me\n\nHidden content")
    }

    func testDefinitionTermPreservesInlineMarkup() {
        let html = "<dl><dt><em>Italic</em> term</dt><dd>defn</dd></dl>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "*Italic* term\n: defn")
    }

    func testTaskListItemsRoundTripFromRenderedHTML() {
        // Rendered HTML commonly serializes a task list as `<li><input type="checkbox"
        // [checked]> …</li>`; the converter promotes that back to Markdown
        // task-list syntax so the native parser re-recognises it.
        let html = "<ul class=\"contains-task-list\"><li class=\"task-list-item\"><input type=\"checkbox\" disabled> Open</li><li class=\"task-list-item\"><input type=\"checkbox\" disabled checked> Done</li></ul>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "- [ ] Open\n- [x] Done")
    }

    func testTaskListIgnoresInputWithoutCheckboxType() {
        // A non-checkbox input must not produce a task-list marker.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<ul><li><input type=\"text\"> field name</li></ul>"),
            "- field name"
        )
    }

    func testRaggedTableRowIsPaddedToColumnCount() {
        let html = "<table><tr><th>A</th><th>B</th></tr><tr><td>1</td></tr></table>"
        XCTAssertEqual(HTMLToMarkdown.convert(html), "| A | B |\n| --- | --- |\n| 1 |  |")
    }

    func testLeadingBlockMarkersInTextAreEscaped() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>1. First sentence.</p>"), "1\\. First sentence.")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>- A dash starts this.</p>"), "\\- A dash starts this.")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>#hashtag is cool</p>"), "\\#hashtag is cool")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>&gt; quote-like prose</p>"), "\\> quote-like prose")
    }

    func testInlineMarkdownPunctuationInTextIsEscaped() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>use *stars* here</p>"), "use \\*stars\\* here")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>see [bracket] text</p>"), "see \\[bracket\\] text")
    }

    func testIntrawordUnderscoresStayUnescaped() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>call my_func(x)</p>"), "call my_func(x)")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>some snake_case ids</p>"), "some snake_case ids")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>a_b_c_d</p>"), "a_b_c_d")
    }

    func testWordBoundaryUnderscoresAreEscaped() {
        // Without the escape these `_`-pairs would re-parse as emphasis.
        XCTAssertEqual(HTMLToMarkdown.convert("<p>Use _x_ here</p>"), "Use \\_x\\_ here")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>_leading word</p>"), "\\_leading word")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>trailing_</p>"), "trailing\\_")
    }

    func testRuleLikeLineInsideParagraphIsEscaped() {
        XCTAssertEqual(HTMLToMarkdown.convert("<p>before<br>---<br>after</p>"), "before  \n\\---  \nafter")
    }

    func testHeadingTextDoesNotEscapeBlockMarkers() {
        XCTAssertEqual(HTMLToMarkdown.convert("<h2>2024 in review</h2>"), "## 2024 in review")
    }

    func testStyledContainerDoesNotWrapStructuredSingleChild() {
        // A styled `<div>` around a single list/table/blockquote must NOT inherit
        // the wrapper's emphasis: wrapping a multi-line block in `==…==` (or any
        // delimiter) doesn't parse and corrupts the structure into one line.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<div style=\"background-color:yellow\"><ul><li>a</li><li>b</li></ul></div>"),
            "- a\n- b"
        )
        XCTAssertEqual(
            HTMLToMarkdown.convert("<div style=\"font-weight:bold\"><blockquote><p>q</p></blockquote></div>"),
            "> q"
        )
    }

    func testStyledContainerStillWrapsSingleParagraphChild() {
        // A styled `<div>` whose only child is an inline-derived paragraph keeps
        // inheriting the emphasis — that path is unchanged.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<div style=\"font-weight:bold\"><p>only</p></div>"),
            "**only**"
        )
    }

    func testTildeIsEscapedSoItDoesNotReparseAsStrikethroughOrSubscript() {
        // `~~x~~` is strikethrough and `~x~` is subscript; literal tildes from
        // HTML text must be escaped so pasted prose round-trips unchanged.
        XCTAssertEqual(HTMLToMarkdown.convert("<p>a ~~b and c~~ d</p>"), "a \\~\\~b and c\\~\\~ d")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>H~2~O</p>"), "H\\~2\\~O")
    }

    func testDoubleEqualsRunIsEscapedButLoneEqualsIsNot() {
        // `==x==` is highlight, so a `==` run is escaped; a lone `=` in prose
        // ("a = b") is common and left untouched to avoid backslash noise.
        XCTAssertEqual(HTMLToMarkdown.convert("<p>mark ==this== up</p>"), "mark \\=\\=this\\=\\= up")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>let x = 5 here</p>"), "let x = 5 here")
    }

    func testAllowListedInlineTagTokensAreEscapedButPlainLessThanIsNot() {
        // A literal `<kbd>` arriving as text (via entities) would re-parse into a
        // styled element, so the `<` is escaped; an arithmetic `<` ("a < b") and
        // a non-allow-listed tag token are left alone.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>type &lt;kbd&gt;S&lt;/kbd&gt; literally</p>"),
            "type \\<kbd>S\\</kbd> literally"
        )
        XCTAssertEqual(HTMLToMarkdown.convert("<p>if a &lt; b then</p>"), "if a < b then")
        XCTAssertEqual(HTMLToMarkdown.convert("<p>&lt;div&gt; is not allow-listed</p>"), "<div> is not allow-listed")
    }
}

/// Round-3 import-fidelity regressions: Latin-1 named entities decode via
/// the shared table, and a colspan cell pads the grid so later cells keep
/// their columns.
final class HTMLToMarkdownFidelityTests: XCTestCase {
    func testLatinOneNamedEntitiesDecode() {
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>Caf&eacute; &mdash; r&eacute;sum&eacute;</p>"),
            "Café — résumé"
        )
    }

    func testColspanCellPadsFollowingColumns() {
        let html = "<table><tr><th>A</th><th>B</th><th>C</th></tr>" +
            "<tr><td colspan=\"2\">ab</td><td>c</td></tr></table>"
        let markdown = HTMLToMarkdown.convert(html) ?? ""
        XCTAssertTrue(
            markdown.contains("| ab |  | c |"),
            "'c' stays in column C after the spanning cell: \(markdown)"
        )
    }

    func testListItemWithTwoParagraphsKeepsBlankSeparator() {
        // Two block children of one <li> must be separated by a blank line, or
        // the indented second paragraph is a lazy continuation of the first and
        // the two collapse into a single paragraph on re-parse.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<ul><li><p>one</p><p>two</p></li></ul>"),
            "- one\n\n  two"
        )
    }

    func testWindows1252NumericReferencesDecodeToTypography() {
        // Word/Windows-origin HTML emits C1-range numeric refs; HTML5 remaps
        // 0x80-0x9F to Windows-1252 typography rather than the invisible C1
        // control characters their raw code points denote.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p>I&#146;m here&#151;ok</p>"),
            "I\u{2019}m here\u{2014}ok"
        )
    }

    func testLinkDestinationWithUnbalancedParenUsesPointyForm() {
        // A bare destination with an unbalanced '(' defeats the editor's
        // paren-balancing link parser on re-parse; the pointy-bracket form is
        // unambiguous.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<p><a href=\"https://ex.com/a(b\">link</a></p>"),
            "[link](<https://ex.com/a(b>)"
        )
    }

    func testTablePaddingStyleDoesNotSpoofAlignment() {
        // padding-left / border-right / margin-left etc. must not be read as
        // text alignment by substring match.
        let md = HTMLToMarkdown.convert(
            "<table><tr><th style=\"padding-left:8px\">H</th></tr><tr><td>x</td></tr></table>"
        ) ?? ""
        XCTAssertTrue(md.contains("| --- |"), md)
        XCTAssertFalse(md.contains(":---"), md)
    }

    func testTableTextAlignStyleIsStillHonored() {
        // A genuine text-align declaration must continue to set alignment.
        let md = HTMLToMarkdown.convert(
            "<table><tr><th style=\"text-align:right\">H</th></tr><tr><td>x</td></tr></table>"
        ) ?? ""
        XCTAssertTrue(md.contains("---:"), md)
    }

    func testCodeBlockStripsSingleLeadingNewline() {
        // The HTML <pre>/<textarea> "ignore a leading newline" rule: a newline
        // immediately starting the code content is presentation noise, not a
        // blank first line of code.
        XCTAssertEqual(
            HTMLToMarkdown.convert("<pre><code>\nlet x = 1\n</code></pre>"),
            "```\nlet x = 1\n```"
        )
    }
}
