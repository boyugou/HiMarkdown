import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

final class MarkdownHTMLExporterTests: XCTestCase {
    func testCustomCSSIsAppendedAfterDefaultStylesheet() {
        let css = "body { background: #001122; }"
        let html = MarkdownHTMLExporter.htmlDocument(from: "# Hi", title: "T", customCSS: css)
        XCTAssertTrue(html.contains(css), "custom CSS should be injected")
        // It must come after the default stylesheet so its rules win.
        let defaultRange = html.range(of: "</style>")!
        XCTAssertTrue(html.range(of: css)!.lowerBound > defaultRange.lowerBound)
    }

    func testEmptyCustomCSSAddsNoExtraStyleBlock() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "# Hi", title: "T", customCSS: "   ")
        XCTAssertEqual(html.components(separatedBy: "<style>").count - 1, 1, "only the default stylesheet")
    }

    func testFrontMatterRendersAsAMetadataBlockOnExport() {
        // The editor shows front matter as a visible metadata card; export
        // silently dropped it entirely (same bucket as blank lines and HTML
        // comments), so an exported document lost its title/author/tags.
        let html = MarkdownHTMLExporter.htmlBody(from: "---\ntitle: Report\nauthor: A. Writer\n---\n\n# Body\n")
        XCTAssertTrue(html.contains("front-matter"), html)
        XCTAssertTrue(html.contains("title: Report"), html)
        XCTAssertTrue(html.contains("author: A. Writer"), html)
        // The delimiter fences themselves are not content.
        XCTAssertFalse(html.contains("---\ntitle"), html)
    }

    func testFencedCodeIsSyntaxHighlightedOnExport() {
        let html = MarkdownHTMLExporter.htmlBody(from: "```swift\nlet x = 1 // note\n```")
        XCTAssertTrue(html.contains("<span class=\"hl-keyword\">let</span>"), html)
        XCTAssertTrue(html.contains("<span class=\"hl-number\">1</span>"), html)
        XCTAssertTrue(html.contains("hl-comment"), html)
    }

    func testFencedCodeNestedInListItemIsSyntaxHighlighted() {
        // A code block inside a list item must be highlighted like a standalone
        // fence (and like the editor), not emitted as plain escaped text.
        let html = MarkdownHTMLExporter.htmlBody(from: "- item\n\n  ```swift\n  let x = 1\n  ```")
        XCTAssertTrue(html.contains("class=\"language-swift\""), html)
        XCTAssertTrue(html.contains("<span class=\"hl-keyword\">let</span>"), html)
    }

    func testFourSpaceIndentedFenceInListItemRendersAsCodeBlock() {
        // A fence indented 4 absolute columns under a `- ` item (content
        // column 2) is only 2 columns past the item's own content column —
        // a real fence per CommonMark's list-relative indentation rule, not
        // "indented code" (which needs ≥4 columns PAST the content column).
        // The parser classifies each line as a separate per-line
        // `.indentedCodeBlock` with no list awareness; the list-run builder
        // must recognize and reassemble the fence, not literal-escape it.
        let html = MarkdownHTMLExporter.htmlBody(from: "- text\n\n    ```swift\n    let x = 1\n    ```")
        XCTAssertTrue(html.contains("class=\"language-swift\""), html)
        XCTAssertTrue(html.contains("<span class=\"hl-keyword\">let</span>"), html)
        XCTAssertFalse(html.contains("```"), "the fence markers must not leak as literal text: \(html)")
    }

    func testFourSpaceIndentedFenceMatchesTheFenceOwnIndentNotJustTheListContentColumn() {
        // The fence's own governing indent (common across its lines) can
        // exceed the list item's bare content column by up to 3 columns and
        // still be a fence; the code body must be dedented by that common
        // amount, not just the item's content column, or a residual indent
        // leaks into the highlighted output.
        let html = MarkdownHTMLExporter.htmlBody(from: "- text\n\n     ```swift\n     let x = 1\n     ```")
        XCTAssertTrue(
            html.contains("<span class=\"hl-keyword\">let</span> x = <span class=\"hl-number\">1</span></code>"),
            html
        )
    }

    func testUnclosedFourSpaceIndentedFenceInListItemStillRendersAsCode() {
        // No closing fence: htmlBody's own top-level behavior for an
        // unterminated fence (run to the end of its source) must carry
        // through the list-run accumulator, not silently drop the body.
        let html = MarkdownHTMLExporter.htmlBody(from: "- text\n\n    ```swift\n    let x = 1")
        XCTAssertTrue(html.contains("class=\"language-swift\""), html)
        XCTAssertTrue(html.contains("<span class=\"hl-keyword\">let</span>"), html)
    }

    func testFourSpaceIndentedFenceInSecondListItemDoesNotLeakIntoTheFirst() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- one\n- two\n\n    ```swift\n    let x = 1\n    ```")
        XCTAssertTrue(html.contains("<li>one</li>") || html.contains("<li><p>one</p></li>"), html)
        XCTAssertTrue(html.contains("class=\"language-swift\""), html)
    }

    func testUnknownLanguageCodeExportsPlainEscaped() {
        let html = MarkdownHTMLExporter.htmlBody(from: "```unknownlang\na < b && c\n```")
        XCTAssertTrue(html.contains("a &lt; b &amp;&amp; c"), html)
        XCTAssertFalse(html.contains("hl-keyword"), html)
    }

    func testLongerFenceEnclosesInnerTripleBacktickAsLiteralContent() {
        // A four-backtick fence closes only on a run of at least four backticks,
        // so an inner ``` fence is preserved verbatim as code content rather
        // than closing the outer block (CommonMark longer-delimiter nesting).
        let source = "````\n```python\nprint(\"x\")\n```\n````"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertTrue(html.contains("```python"), html)
        XCTAssertTrue(html.contains("print(&quot;x&quot;)") || html.contains("print(\"x\")"), html)
        // Exactly one code block was produced (the inner ``` did not split it).
        XCTAssertEqual(html.components(separatedBy: "<pre").count - 1, 1, html)
    }

    func testLongerTildeFenceEnclosesInnerTildeFenceAsLiteralContent() {
        // The longer-delimiter nesting rule applies to tilde fences too: a
        // four-tilde opener is closed only by a four-or-more tilde run.
        let source = "~~~~\n~~~\nliteral\n~~~\n~~~~"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertTrue(html.contains("~~~"), html)
        XCTAssertTrue(html.contains("literal"), html)
        XCTAssertEqual(html.components(separatedBy: "<pre").count - 1, 1, html)
    }

    func testHighlightCSSPresentWithLightAndDarkColors() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "x", title: "T")
        XCTAssertTrue(html.contains(".hl-keyword { color: #b02275; }"), "light keyword color")
        XCTAssertTrue(html.contains(".hl-keyword { color: #ff7dbb; }"), "dark keyword color")
    }

    func testHeadingRendersAsH1WithSlugAnchor() {
        let html = MarkdownHTMLExporter.htmlBody(from: "# Hello World")
        XCTAssertTrue(html.contains("<h1 id=\"hello-world\">Hello World</h1>"), html)
    }

    func testDuplicateHeadingSlugsAreUnique() {
        let html = MarkdownHTMLExporter.htmlBody(from: "# Dup\n\n# Dup")
        XCTAssertTrue(html.contains("<h1 id=\"dup\">"), html)
        XCTAssertTrue(html.contains("<h1 id=\"dup-1\">"), html)
    }

    func testHeadingSlugCollapsesDashAndPunctuationRuns() {
        // En dash (U+2013), em dash (U+2014), and surrounding whitespace all
        // collapse to single hyphens — slug-style, not converted to --/---.
        let html = MarkdownHTMLExporter.htmlBody(from: "# A \u{2013} B \u{2014} C")
        XCTAssertTrue(html.contains("id=\"a-b-c\""), html)
    }

    func testHeadingSlugWithNoAlphanumericsBecomesSection() {
        let html = MarkdownHTMLExporter.htmlBody(from: "# \u{2014}\u{2014}\u{2014}")
        XCTAssertTrue(html.contains("id=\"section\""), html)
    }

    func testTocExpandsToNestedHeadingLinks() {
        let html = MarkdownHTMLExporter.htmlBody(from: "[toc]\n\n# First\n\n## Sub A\n\n## Sub B\n\n# Second")
        XCTAssertEqual(
            html.components(separatedBy: "<nav class=\"toc\">").count - 1, 1, "one toc nav"
        )
        XCTAssertTrue(html.contains(
            "<nav class=\"toc\"><ul><li><a href=\"#first\">First</a>"
                + "<ul><li><a href=\"#sub-a\">Sub A</a></li><li><a href=\"#sub-b\">Sub B</a></li></ul>"
                + "</li><li><a href=\"#second\">Second</a></li></ul></nav>"
        ), html)
    }

    func testTocAbsentWhenNoDirective() {
        let html = MarkdownHTMLExporter.htmlBody(from: "# Only heading")
        XCTAssertFalse(html.contains("toc"), html)
    }

    func testTocWithoutHeadingsEmitsNothing() {
        // `[TOC]` with no headings to link should not leave a leading blank
        // line in the joined output. The directive is suppressed entirely.
        let html = MarkdownHTMLExporter.htmlBody(from: "[TOC]\n\nNo headings.")
        XCTAssertEqual(html, "<p>No headings.</p>")
    }

    func testStrongRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**bold**")
        XCTAssertTrue(html.contains("<strong>bold</strong>"), html)
    }

    func testEmphasisRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "_italic_")
        XCTAssertTrue(html.contains("<em>italic</em>"), html)
    }

    func testLinkRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "[link](http://example.com)")
        XCTAssertTrue(html.contains("<a href=\"http://example.com\">link</a>"), html)
    }

    func testUnorderedListRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n- b")
        XCTAssertTrue(html.contains("<ul>"), html)
        let count = html.components(separatedBy: "<li>").count - 1
        XCTAssertEqual(count, 2, html)
    }

    func testOrderedListRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "1. a\n2. b")
        XCTAssertTrue(html.contains("<ol>"), html)
    }

    func testBlockquoteRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "> quote")
        XCTAssertTrue(html.contains("<blockquote>"), html)
    }

    func testBlockquoteWrapsContentInParagraph() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "> quote"), "<blockquote><p>quote</p></blockquote>")
    }

    func testNestedBlockquote() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> > deep"),
            "<blockquote><blockquote><p>deep</p></blockquote></blockquote>"
        )
    }

    func testBlockquoteWithHeadingAndText() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> # Title\n> text"),
            "<blockquote><h1 id=\"title\">Title</h1>\n<p>text</p></blockquote>"
        )
    }

    func testBlockquoteWithList() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> - a\n> - b"),
            "<blockquote><ul><li>a</li><li>b</li></ul></blockquote>"
        )
    }

    func testThematicBreakRendering() {
        let html = MarkdownHTMLExporter.htmlBody(from: "---")
        XCTAssertTrue(html.contains("<hr"), html)
    }

    func testHTMLEscaping() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<script>")
        XCTAssertFalse(html.contains("<script>"), html)
        XCTAssertTrue(html.contains("&lt;script&gt;"), html)
    }

    func testTableRendering() {
        let source = """
        | A | B |
        | - | - |
        | 1 | 2 |
        """
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertTrue(html.contains("<table>"), html)
        XCTAssertTrue(html.contains("<thead>"), html)
        XCTAssertTrue(html.contains("<tbody>"), html)
    }

    func testTableCellsRenderInlineMarkdown() {
        let html = MarkdownHTMLExporter.htmlBody(from: "| **b** | [x](https://e.com) |\n| - | - |\n| `c` | _i_ |")
        XCTAssertTrue(html.contains("<th><strong>b</strong></th>"), html)
        XCTAssertTrue(html.contains("<th><a href=\"https://e.com\">x</a></th>"), html)
        XCTAssertTrue(html.contains("<td><code spellcheck=\"false\">c</code></td>"), html)
        XCTAssertTrue(html.contains("<td><em>i</em></td>"), html)
    }

    func testTableEscapedPipeIsLiteralInCell() {
        // `\|` is a literal pipe inside a cell, not a column separator.
        let html = MarkdownHTMLExporter.htmlBody(from: "| a \\| b | c |\n| - | - |\n| 1 | 2 |")
        XCTAssertTrue(html.contains("<th>a | b</th>"), html)
        XCTAssertTrue(html.contains("<th>c</th>"), html)
        XCTAssertFalse(html.contains("a \\"), html)  // no stray backslash, no extra column
    }

    func testCompactTerminalBackslashesDoNotAddAnExportColumn() {
        // Two backslashes are literal content. The following pipe closes the row.
        let source = "Name|Path\n---|---\n𠀀|folder\\\\|"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertEqual(html.components(separatedBy: "<td>").count - 1, 2, html)
        XCTAssertEqual(html.components(separatedBy: "<th>").count - 1, 2, html)
        XCTAssertTrue(html.contains("<td>𠀀</td>"), html)
    }

    // A data row with MORE cells than the header widens the WHOLE table to the
    // widest row and pads shorter rows — the uniform grid the editor draws
    // (`MarkdownTableGridLayout` takes `rows.map(\.count).max()`). Previously the
    // export padded only up to the header count, so an over-full row produced a
    // ragged table whose rows had different cell counts (header 2, that row 3).
    func testOverfullRowWidensTableUniformlyMatchingEditor() {
        let html = MarkdownHTMLExporter.htmlBody(from: "| A | B |\n| - | - |\n| 1 | 2 |\n| 3 | 4 | 5 |")
        XCTAssertEqual(
            html,
            "<table><thead><tr><th>A</th><th>B</th><th></th></tr></thead>"
                + "<tbody><tr><td>1</td><td>2</td><td></td></tr>"
                + "<tr><td>3</td><td>4</td><td>5</td></tr></tbody></table>",
            html
        )
    }

    func testShortRowStillPadsToHeaderWidth() {
        let html = MarkdownHTMLExporter.htmlBody(from: "| A | B | C |\n| - | - | - |\n| 1 |")
        XCTAssertEqual(
            html,
            "<table><thead><tr><th>A</th><th>B</th><th>C</th></tr></thead>"
                + "<tbody><tr><td>1</td><td></td><td></td></tr></tbody></table>",
            html
        )
    }

    func testAlertRendering() {
        let source = "> [!NOTE]\n> body"
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        XCTAssertTrue(html.contains("alert-note"), html)
    }

    func testExportStylesheetTitlesEveryAlertKind() {
        // Alert callouts need a visible type label; the exporter emits no
        // title element, so the stylesheet must supply one via ::before for each
        // kind. A missing rule would render an untitled colored bar.
        for kind in ["note", "tip", "important", "warning", "caution"] {
            XCTAssertTrue(defaultCSS.contains("blockquote.alert-\(kind)::before"), kind)
        }
    }

    func testPrintStylesheetOptsBackgroundsIntoPrintRendering() {
        // WebKit's print pipeline (both the PDF and PNG macOS exports render
        // through it) drops every element's background color/image by
        // default, matching a browser's "print backgrounds" setting being
        // off. Without opting back in via print-color-adjust, a code block's
        // panel, a table header's shading, and an alert callout's tint all
        // silently lose their fill in the exported PDF/PNG — confirmed via a
        // real PDF rasterization: the `pre` background's exact pixel color
        // (#f6f8fa) was present 0 times before this rule and ~36k times after,
        // precisely where the code block sits. Must be `*`, not just `body`:
        // the property does not inherit.
        guard let printBlockRange = defaultCSS.range(of: "@media print {") else {
            return XCTFail("no @media print block in the stylesheet")
        }
        let printBlock = defaultCSS[printBlockRange.lowerBound...]
        XCTAssertTrue(printBlock.contains("-webkit-print-color-adjust: exact"), defaultCSS)
        XCTAssertTrue(printBlock.contains("print-color-adjust: exact"), defaultCSS)
    }

    func testExportStylesheetStylesDefinitionLists() {
        // The exporter emits <dl>/<dt>/<dd>; without these rules the terms would
        // render at body weight with no description indent.
        XCTAssertTrue(defaultCSS.contains("dt {"), defaultCSS)
        XCTAssertTrue(defaultCSS.contains("dd {"), defaultCSS)
    }

    func testMermaidBlockExportsAsMermaidPre() {
        let html = MarkdownHTMLExporter.htmlBody(from: "```mermaid\ngraph TD; A-->B;\n```")
        XCTAssertTrue(html.contains("<pre spellcheck=\"false\" class=\"mermaid\">"), html)
        XCTAssertTrue(html.contains("graph TD; A--&gt;B;"), html)  // text content escaped but preserved
        XCTAssertFalse(html.contains("<code class=\"language-mermaid\""), html)
    }

    func testNonMermaidCodeBlockStillUsesCodeElement() {
        let html = MarkdownHTMLExporter.htmlBody(from: "```swift\nlet x = 1\n```")
        XCTAssertTrue(html.contains("<code class=\"language-swift\">"), html)
    }

    func testDocumentWithMermaidInjectsLoader() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "```mermaid\ngraph TD; A-->B;\n```", title: "T")
        XCTAssertTrue(html.contains("mermaid.esm.min.mjs"), html)
        XCTAssertTrue(html.contains("mermaid.initialize"), html)
    }

    func testDocumentWithoutMermaidOmitsLoader() {
        // The .mermaid CSS rule is always present; only the loader script is
        // conditional, so assert on that rather than the bare word.
        let html = MarkdownHTMLExporter.htmlDocument(from: "Just text", title: "T")
        XCTAssertFalse(html.contains("mermaid.esm.min.mjs"), html)
    }

    func testSoftWrappedLinesFormOneParagraph() {
        // Consecutive non-blank lines are one paragraph (CommonMark), not one
        // <p> per source line.
        let html = MarkdownHTMLExporter.htmlBody(from: "alpha\nbeta\ngamma")
        XCTAssertEqual(html, "<p>alpha\nbeta\ngamma</p>")
    }

    func testHardBreakStaysWithinOneParagraph() {
        let html = MarkdownHTMLExporter.htmlBody(from: "alpha  \nbeta")
        XCTAssertEqual(html, "<p>alpha<br>\nbeta</p>")
    }

    func testBlankLineSeparatesParagraphs() {
        let html = MarkdownHTMLExporter.htmlBody(from: "alpha\n\nbeta")
        XCTAssertEqual(html, "<p>alpha</p>\n<p>beta</p>")
    }

    func testLooseListStaysOneList() {
        // A blank line between items must not split the list into two <ul>s, and
        // it makes the list loose: every item's text is wrapped in <p>.
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n\n- b")
        XCTAssertEqual(html, "<ul><li><p>a</p></li><li><p>b</p></li></ul>")
    }

    func testBlankBeforeSublistMakesContainingListLoose() {
        // CommonMark: an item directly containing two blank-separated block
        // children (its paragraph and a nested sublist) makes the CONTAINING
        // list loose, even though the inner sublist stays tight.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n\n  - b"),
            "<ul><li><p>a</p><ul><li>b</li></ul></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n\n  - b\n- c"),
            "<ul><li><p>a</p><ul><li>b</li></ul></li><li><p>c</p></li></ul>"
        )
        // Control: no blank before the sublist stays tight.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  - b"),
            "<ul><li>a<ul><li>b</li></ul></li></ul>"
        )
    }

    func testMultiParagraphListItem() {
        // An indented paragraph after a blank line belongs to the item; the list
        // is loose, so the first line is also wrapped in <p>.
        let html = MarkdownHTMLExporter.htmlBody(from: "- first\n\n  second para\n- next")
        XCTAssertEqual(html, "<ul><li><p>first</p><p>second para</p></li><li><p>next</p></li></ul>")
    }

    func testOrderedMultiParagraphListItem() {
        let html = MarkdownHTMLExporter.htmlBody(from: "1. a\n\n   continued\n2. b")
        XCTAssertEqual(html, "<ol><li><p>a</p><p>continued</p></li><li><p>b</p></li></ol>")
    }

    func testFencedCodeInListItemDoesNotDuplicateIndentedBody() {
        // A fence absorbed into a list item whose body line is indented 4+
        // columns was emitted twice: once as the fence, once as a leaked
        // per-line indented-code block.
        let html = MarkdownHTMLExporter.htmlBody(from: "- item\n\n  ```text\n      indented body\n  ```")
        XCTAssertEqual(html.components(separatedBy: "<pre").count - 1, 1, html)
        XCTAssertEqual(html.components(separatedBy: "indented body").count - 1, 1, html)
    }

    func testFencedCodeInListItemKeepsMarkdownLookingLinesLiteral() {
        // Body lines that look like a heading or quote must stay inside the one
        // code block, not render as sibling <h1>/<blockquote> elements.
        let html = MarkdownHTMLExporter.htmlBody(from: "- item\n\n  ```\n  # not a heading\n  > not a quote\n  ```")
        XCTAssertEqual(html.components(separatedBy: "<pre").count - 1, 1, html)
        XCTAssertFalse(html.contains("<h1"), html)
        XCTAssertFalse(html.contains("<blockquote"), html)
    }

    func testIndentedContinuationMergesIntoItemParagraph() {
        // No blank line before the indented continuation: CommonMark treats it
        // as a soft-wrap of the item's first paragraph, not a separate block.
        let html = MarkdownHTMLExporter.htmlBody(from: "- First line that\n  continues here\n- Second")
        XCTAssertEqual(
            html,
            "<ul><li>First line that\ncontinues here</li><li>Second</li></ul>"
        )
    }

    func testMultipleIndentedContinuationLinesAllMerge() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n  b\n  c")
        XCTAssertEqual(html, "<ul><li>a\nb\nc</li></ul>")
    }

    func testIndentedContinuationFollowedBySublistKeepsItemTight() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n  cont\n  - sub")
        XCTAssertEqual(html, "<ul><li>a\ncont<ul><li>sub</li></ul></li></ul>")
    }

    func testNonIndentedParagraphTerminatesList() {
        // A non-indented paragraph after a blank ends the list rather than being
        // absorbed as a continuation.
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n\nafter")
        XCTAssertEqual(html, "<ul><li>a</li></ul>\n<p>after</p>")
    }

    func testListFollowedByParagraphTerminates() {
        // A blank that ends the list (followed by a paragraph) must not absorb it.
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n- b\n\nafter")
        XCTAssertEqual(html, "<ul><li>a</li><li>b</li></ul>\n<p>after</p>")
    }

    func testOrderedListStartsAtOneNeedsNoAttribute() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "1. a\n2. b"), "<ol><li>a</li><li>b</li></ol>")
    }

    func testOrderedListPreservesStartNumber() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "3. first\n4. second"),
            "<ol start=\"3\"><li>first</li><li>second</li></ol>"
        )
    }

    func testNestedOrderedListStartNumber() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- A\n  5. five\n  6. six"),
            "<ul><li>A<ol start=\"5\"><li>five</li><li>six</li></ol></li></ul>"
        )
    }

    func testFlatUnorderedListUnchanged() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n- b")
        XCTAssertEqual(html, "<ul><li>a</li><li>b</li></ul>")
    }

    func testNestedUnorderedListNests() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- A\n  - A1\n  - A2\n- B")
        XCTAssertEqual(html, "<ul><li>A<ul><li>A1</li><li>A2</li></ul></li><li>B</li></ul>")
    }

    func testNestedOrderedInsideUnordered() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- A\n  1. one\n  2. two")
        XCTAssertEqual(html, "<ul><li>A<ol><li>one</li><li>two</li></ol></li></ul>")
    }

    func testDeeplyNestedList() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- A\n  - B\n    - C")
        XCTAssertEqual(html, "<ul><li>A<ul><li>B<ul><li>C</li></ul></li></ul></li></ul>")
    }

    func testNumberedTasksAndPlainItemsShareOneOrderedList() {
        let html = MarkdownHTMLExporter.htmlBody(from: "5) [ ] Collect\n6) Label\n7) [x] Store")
        XCTAssertEqual(
            html,
            "<ol start=\"5\"><li><input type=\"checkbox\" disabled> Collect</li>"
                + "<li>Label</li><li><input type=\"checkbox\" disabled checked> Store</li></ol>"
        )
    }

    func testNestedTaskList() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- [ ] A\n  - [x] B")
        XCTAssertEqual(
            html,
            "<ul class=\"task-list\"><li><input type=\"checkbox\" disabled> A"
                + "<ul class=\"task-list\"><li><input type=\"checkbox\" disabled checked> B</li></ul></li></ul>"
        )
    }

    func testFootnoteHasBackReferenceLink() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Cite[^1] it.\n\n[^1]: the note")
        XCTAssertTrue(html.contains("<sup id=\"fnref:1:1\">"), html)            // reference anchor target
        XCTAssertTrue(html.contains("<li id=\"fn:1\">"), html)               // definition target
        XCTAssertTrue(html.contains("href=\"#fnref:1:1\" class=\"footnote-backref\""), html)  // back-link
    }

    func testFootnotesSectionOrdersByFirstReferenceNotDefinition() {
        // `[^a]` is referenced before `[^b]` but defined after it. The footnotes
        // section must list a before b (first-reference order, the near-universal
        // footnote convention) rather than definition order.
        let html = MarkdownHTMLExporter.htmlBody(from: "First[^a] second[^b].\n\n[^b]: bee\n\n[^a]: ay\n")
        guard let aIndex = html.range(of: ">ay <a")?.lowerBound,
              let bIndex = html.range(of: ">bee <a")?.lowerBound else {
            return XCTFail("expected both footnote items in: \(html)")
        }
        XCTAssertLessThan(aIndex, bIndex, "footnote a (referenced first) must precede b: \(html)")
    }

    func testMultiParagraphFootnoteAbsorbsIndentedContinuation() {
        // Multi-paragraph footnote: indented continuation lines become
        // additional paragraphs inside the footnote item, not a separate code
        // block.
        let html = MarkdownHTMLExporter.htmlBody(from: "ref[^1]\n\n[^1]: First para.\n\n    Second para.")
        XCTAssertTrue(html.contains("<li id=\"fn:1\"><p>First para.</p>"), html)
        XCTAssertTrue(html.contains("<p>Second para.</p>"), html)
        XCTAssertFalse(html.contains("<pre spellcheck=\"false\"><code>"), html)  // not a code block
        // Single-paragraph footnotes are unchanged (no <p> wrap).
        let single = MarkdownHTMLExporter.htmlBody(from: "ref[^1]\n\n[^1]: just one")
        XCTAssertTrue(single.contains("<li id=\"fn:1\">just one"), single)
    }

    func testMathFenceExportsAsDisplayMath() {
        let html = MarkdownHTMLExporter.htmlBody(from: "```math\nx = y + 1\n```")
        XCTAssertTrue(html.contains("<div class=\"math math-block\">\\[x = y + 1\\]</div>"), html)
        XCTAssertFalse(html.contains("language-math"), html)
    }

    func testMathFenceInjectsMathJaxLoader() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "```math\n\\frac{1}{2}\n```", title: "T")
        XCTAssertTrue(html.contains("tex-mml-chtml.js"), html)
    }

    func testProsePreservesHTMLEntities() {
        // Named, decimal, and hex entities in prose pass through so the browser
        // renders the character, rather than being escaped to literal text.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "A &copy; B"), "<p>A &copy; B</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "dash &#8212; here"), "<p>dash &#8212; here</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "hex &#x2014; here"), "<p>hex &#x2014; here</p>")
    }

    func testProseEscapesLoneAmpersand() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "a & b"), "<p>a &amp; b</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "AT&T sales"), "<p>AT&amp;T sales</p>")
    }

    func testCodeStillEscapesEntities() {
        // Inside code, an entity must stay literal (escaped), not be preserved.
        XCTAssertTrue(
            MarkdownHTMLExporter.htmlBody(from: "use `&copy;` now")
                .contains("<code spellcheck=\"false\">&amp;copy;</code>")
        )
        XCTAssertTrue(MarkdownHTMLExporter.htmlBody(from: "```\n&copy;\n```").contains("&amp;copy;"))
    }

    func testBareURLExportsWithoutInfiniteRecursion() {
        // A bare URL is a link span whose contentRange equals its sourceRange;
        // rendering its inside must not re-select the span and recurse until the
        // stack overflows. The link renders once with the URL as its text.
        let html = MarkdownHTMLExporter.htmlBody(from: "See https://example.com/a/b for details.")
        XCTAssertTrue(html.contains("href=\"https://example.com/a/b\""), html)
        XCTAssertEqual(html.components(separatedBy: "<a ").count - 1, 1, "expected exactly one anchor")
    }

    func testAutolinkExportsWithoutInfiniteRecursion() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<https://example.com>")
        XCTAssertTrue(html.contains("href=\"https://example.com\""), html)
    }

    func testDocumentWrapper() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "Hi", title: "T")
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"), html)
        XCTAssertTrue(html.contains("<title>T</title>"), html)
    }

    func testHTMLExportRespectsDisabledSyntaxOptions() {
        let source = "==mark== $x$ [^1]\n\n[^1]: footnote"
        let html = MarkdownHTMLExporter.htmlBody(
            from: source,
            syntaxOptions: MarkdownSyntaxOptions(highlight: false, inlineMath: false, footnotes: false)
        )

        XCTAssertFalse(html.contains("<mark>"), html)
        XCTAssertFalse(html.contains("math-inline"), html)
        XCTAssertFalse(html.contains("footnotes"), html)
        XCTAssertTrue(html.contains("==mark=="), html)
        XCTAssertTrue(html.contains("$x$"), html)
        XCTAssertFalse(html.contains("href=\"#fn:1\""), html)
    }

    func testHTMLBlockPassesThroughVerbatim() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<details>\n<summary>More</summary>\nBody\n</details>")
        XCTAssertEqual(html, "<details>\n<summary>More</summary>\nBody\n</details>")
    }

    func testHTMLBlockEndsAtBlankLineThenMarkdownResumes() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<div>\nx\n</div>\n\nNormal **para**.")
        XCTAssertEqual(html, "<div>\nx\n</div>\n<p>Normal <strong>para</strong>.</p>")
    }

    func testNonAllowListedHTMLBlockIsEscaped() {
        // script is not in the block allow-list; it stays escaped paragraph text.
        let html = MarkdownHTMLExporter.htmlBody(from: "<script>\nalert(1)\n</script>")
        XCTAssertTrue(html.contains("&lt;script&gt;"), html)
        XCTAssertFalse(html.contains("<script>"), html)
    }

    func testIndentedHTMLIsCodeNotBlock() {
        // Four leading spaces make it an indented code block, not an HTML block.
        let html = MarkdownHTMLExporter.htmlBody(from: "    <div>code</div>")
        XCTAssertEqual(html, "<pre spellcheck=\"false\"><code>&lt;div&gt;code&lt;/div&gt;</code></pre>")
    }

    func testNestedFormattingInSubSupUnderlineAndInlineHTMLTags() {
        // sub/sup/htmlUnderline/htmlInlineTag now resolve nested formatting
        // (strong/em/etc.) via the same recursive path that strong/em/highlight
        // already use, so all inline containers behave consistently.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "H~**2**~O"),
            "<p>H<sub><strong>2</strong></sub>O</p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "x^**2**^"),
            "<p>x<sup><strong>2</strong></sup></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "<u>**b**</u>"),
            "<p><u><strong>b</strong></u></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "<kbd>**B**</kbd>"),
            "<p><kbd><strong>B</strong></kbd></p>"
        )
    }

    func testFootnoteShapedLabelDoesNotBecomeReferenceLink() {
        // With footnotes disabled, `[^1]: note` was being claimed as a
        // reference-link definition with label `^1`, so `[^1]` rendered as a
        // stray `<a href="note">^1</a>`. A `[^…]` label is reserved for the
        // footnote extension and must never form a reference link.
        let off = MarkdownSyntaxOptions(footnotes: false)
        let html = MarkdownHTMLExporter.htmlBody(from: "see [^1]\n\n[^1]: note", syntaxOptions: off)
        XCTAssertFalse(html.contains("href=\"note\""), html)
        XCTAssertTrue(html.contains("[^1]"), html)
    }

    func testAbsorbedBlockAttachesToCorrectListDepth() {
        // A blockquote indented to outer-content-column belongs to the outer
        // item, not the most-recent nested item.
        let outer = MarkdownHTMLExporter.htmlBody(from: "- a\n  - nested\n  > outer quote")
        XCTAssertEqual(
            outer,
            "<ul><li><p>a</p><ul><li>nested</li></ul><blockquote><p>outer quote</p></blockquote></li></ul>"
        )
        // And it renders AFTER the sublist (source order).
        let after = MarkdownHTMLExporter.htmlBody(from: "- a\n  - sub\n  > after")
        XCTAssertEqual(
            after,
            "<ul><li><p>a</p><ul><li>sub</li></ul><blockquote><p>after</p></blockquote></li></ul>"
        )
        // Before-sublist case still works.
        let before = MarkdownHTMLExporter.htmlBody(from: "- a\n  > before\n  - nested")
        XCTAssertEqual(
            before,
            "<ul><li><p>a</p><blockquote><p>before</p></blockquote><ul><li>nested</li></ul></li></ul>"
        )
    }

    func testListItemBodyContinuationsKeepSourceOrder() {
        // Paragraph, blockquote, and fenced-code continuations inside a single
        // list item must render in source order — previously paragraphs were
        // emitted before any block continuations regardless of where they
        // appeared in the source.
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n  > q\n\n  para\n\n  ```\n  code\n  ```")
        XCTAssertEqual(
            html,
            "<ul><li><p>a</p><blockquote><p>q</p></blockquote><p>para</p><pre spellcheck=\"false\"><code>code</code></pre></li></ul>"
        )
    }

    func testListItemAbsorbsIndentedHeadingHRMathAlert() {
        // The list-item absorption pattern extends to heading, thematic break,
        // math block, and alert blocks indented under the marker.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  # H"),
            "<ul><li><p>a</p><h1>H</h1></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  ---"),
            "<ul><li><p>a</p><hr></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  $$\n  E=mc^2\n  $$"),
            "<ul><li><p>a</p><div class=\"math math-block\">\\[E=mc^2 \\tag{1}\\]</div></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  > [!NOTE]\n  > body"),
            "<ul><li><p>a</p><blockquote class=\"alert alert-note\"><p>body</p></blockquote></li></ul>"
        )
    }

    func testListItemAbsorbsIndentedTable() {
        // A pipe table indented under a list-item marker renders inside the
        // `<li>` as a single `<table>`, not as a sibling block below the list.
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n  | x | y |\n  | - | - |\n  | 1 | 2 |")
        XCTAssertEqual(
            html,
            "<ul><li><p>a</p><table><thead><tr><th>x</th><th>y</th></tr></thead><tbody><tr><td>1</td><td>2</td></tr></tbody></table></li></ul>"
        )
    }

    func testListItemAbsorbsIndentedBlockquote() {
        // A `>` line indented under a list-item marker is part of the item per
        // CommonMark and renders as a `<blockquote>` inside the `<li>`.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  > quoted"),
            "<ul><li><p>a</p><blockquote><p>quoted</p></blockquote></li></ul>"
        )
        // Multiple consecutive `>` lines coalesce into one blockquote.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  > line1\n  > line2"),
            "<ul><li><p>a</p><blockquote><p>line1\nline2</p></blockquote></li></ul>"
        )
    }

    func testListItemAbsorbsIndentedFencedCodeBlock() {
        // A fenced code block indented under a list item is part of the item
        // per CommonMark; the inline body wraps in `<p>` (item becomes loose)
        // and the code follows inside the same `<li>` with the list-content
        // indent stripped from the body.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "1. start\n   ```\n   code\n   ```"),
            "<ol><li><p>start</p><pre spellcheck=\"false\"><code>code</code></pre></li></ol>"
        )
        // A language-tagged fence nested in a list is syntax-highlighted, same
        // as a standalone fence.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- start\n  ```swift\n  let x = 1\n  ```"),
            "<ul><li><p>start</p><pre spellcheck=\"false\"><code class=\"language-swift\"><span class=\"hl-keyword\">let</span> x = <span class=\"hl-number\">1</span></code></pre></li></ul>"
        )
        // A non-indented fenced block is NOT absorbed (separate from the list).
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "1. item\n\n```\nnot in list\n```"),
            "<ol><li>item</li></ol>\n<pre spellcheck=\"false\"><code>not in list</code></pre>"
        )
    }

    func testBlockquoteAbsorbsLazyContinuation() {
        // CommonMark: a non-`>` paragraph line immediately after a `>` line
        // (no blank between) is part of the blockquote.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> q\nlazy"),
            "<blockquote><p>q\nlazy</p></blockquote>"
        )
        // A blank line terminates lazy continuation.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> q\n\ntext"),
            "<blockquote><p>q</p></blockquote>\n<p>text</p>"
        )
    }

    func testInlineBRTagBecomesHardLineBreak() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "line1<br>line2"),
            "<p>line1<br>line2</p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "line1<br/>line2"),
            "<p>line1<br>line2</p>"
        )
        // Escaped `\<br>` stays literal.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "a \\<br>b"),
            "<p>a &lt;br&gt;b</p>"
        )
    }

    func testHTMLDocumentHasViewportMeta() {
        let doc = MarkdownHTMLExporter.htmlDocument(from: "# H", title: "T")
        XCTAssertTrue(doc.contains("viewport"), doc)
        XCTAssertTrue(doc.contains("initial-scale=1"), doc)
    }

    func testOrderedListSeparatorFormsDifferentFamily() {
        // CommonMark: `.` and `)` ordered markers are different families and
        // open separate `<ol>` elements.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "1. a\n2) b"),
            "<ol><li>a</li></ol><ol start=\"2\"><li>b</li></ol>"
        )
    }

    func testFootnoteReferenceResolvesInsideTableAndAlert() {
        // Recursive inline rendering (table cells, alert bodies) used to lose
        // the document's footnote-definition set and emit literal `[^1]`.
        let tableHTML = MarkdownHTMLExporter.htmlBody(from: "| [^1] | x |\n| - | - |\n| a | b |\n\n[^1]: note")
        XCTAssertTrue(tableHTML.contains("<sup id=\"fnref:1:1\">"), tableHTML)
        let alertHTML = MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> See[^a]\n\n[^a]: defined")
        XCTAssertTrue(alertHTML.contains("<sup id=\"fnref:1:1\">"), alertHTML)
    }

    func testMermaidAndMathFencesInsideListItemsRenderSpecialContainers() {
        // ```mermaid``` and ```math``` inside a list item must produce the same
        // diagram / display-math containers the top-level renderer emits, not
        // a generic <pre spellcheck=\"false\"><code class="language-..."> code block.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- item\n  ```mermaid\n  graph LR\n  A-->B\n  ```"),
            "<ul><li><p>item</p><pre spellcheck=\"false\" class=\"mermaid\">graph LR\nA--&gt;B</pre></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- item\n  ```math\n  E=mc^2\n  ```"),
            "<ul><li><p>item</p><div class=\"math math-block\">\\[E=mc^2\\]</div></li></ul>"
        )
    }

    func testUnorderedListMarkerChangeStartsNewListElement() {
        // Per CommonMark, switching bullet marker family (`-`/`*`/`+`)
        // closes the current `<ul>` and opens another — mirroring how
        // ordered items already split on a `.`/`)` separator change.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n- b\n* c\n* d"),
            "<ul><li>a</li><li>b</li></ul><ul><li>c</li><li>d</li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- one\n+ two"),
            "<ul><li>one</li></ul><ul><li>two</li></ul>"
        )
        // Same-marker run stays one list.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n- b\n- c"),
            "<ul><li>a</li><li>b</li><li>c</li></ul>"
        )
    }

    func testConsecutiveThematicBreaksAreNotEmptyFrontmatter() {
        // `---\n\n---` was being parsed as empty YAML frontmatter (then
        // hidden), losing both thematic breaks. Empty frontmatter is
        // indistinguishable from two `<hr>`s; users typing `---\n\n---` mean
        // the latter, so the parser now requires a non-blank line between the
        // delimiters before treating them as frontmatter.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "---\n\n---"), "<hr>\n<hr>")
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "---\n\n---\n\n---"),
            "<hr>\n<hr>\n<hr>"
        )
        // A non-blank YAML line still marks real frontmatter, which now renders
        // as a visible metadata block (see testFrontMatterRendersAsAMetadataBlockOnExport).
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "---\ntitle: foo\n---\n\n# H"),
            "<pre class=\"front-matter\" spellcheck=\"false\"><code>title: foo</code></pre>\n<h1 id=\"h\">H</h1>"
        )
    }

    func testNestedListItemAbsorbsIndentedContinuation() {
        // `     more` is at the sublist's content column, not four columns
        // past it, so CommonMark treats it as a soft-broken continuation of
        // the sublist item — not a separate code block or a paragraph
        // attached to the outer item. The list-content column is now read
        // straight from the markup length (which already includes the
        // leading indent) so nested entries get the correct contentIndent.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "1. a\n   - sub\n     more"),
            "<ol><li>a<ul><li>sub\nmore</li></ul></li></ol>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  - sub\n    more"),
            "<ul><li>a<ul><li>sub\nmore</li></ul></li></ul>"
        )
    }

    func testIndentedContinuationStartingWithBlockMarkerRendersAsBlock() {
        // A `>` at the sublist's content column was being escaped to literal
        // text because the parser tagged the line as indented code. The
        // exporter now reparses such continuations whose stripped text opens
        // a block construct (blockquote or ATX heading) so the embedded
        // markup renders inside the item.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  - b\n    > quote inside b"),
            "<ul><li>a<ul><li><p>b</p><blockquote><p>quote inside b</p></blockquote></li></ul></li></ul>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "- a\n  - sub\n    # heading inside"),
            "<ul><li>a<ul><li><p>sub</p><h1 id=\"heading-inside\">heading inside</h1></li></ul></li></ul>"
        )
    }

    func testIndentedCodeInNestedListItemUsesItemContentColumn() {
        // 8-space indent under `  - item` (content column 4) is column + 4,
        // so it stays a code block inside the item rather than soft-breaking
        // into the item text.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "  - item\n\n        code"),
            "<ul><li><p>item</p><pre spellcheck=\"false\"><code>code</code></pre></li></ul>"
        )
    }

    func testDefinitionListAbsorbsMultiParagraphAndLazyContinuation() {
        // Pandoc / PHP-Markdown-Extra extension: a blank-separated indented
        // paragraph following a `:` description becomes a second paragraph
        // inside the same `<dd>`; an unblanked indented continuation soft-
        // breaks into the description.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "Term\n: Defn first\n\n  Defn second"),
            "<dl><dt>Term</dt><dd><p>Defn first</p><p>Defn second</p></dd></dl>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "Term\n: Defn first\n  Defn second-line"),
            "<dl><dt>Term</dt><dd>Defn first\nDefn second-line</dd></dl>"
        )
        // A non-indented paragraph after the dl correctly stays outside it.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "Term\n: Defn\n\nseparate paragraph"),
            "<dl><dt>Term</dt><dd>Defn</dd></dl>\n<p>separate paragraph</p>"
        )
    }

    func testOrphanFootnoteDefinitionsAreOmitted() {
        // A footnote definition whose label is never referenced should not
        // emit a stray <section class="footnotes"> — only used definitions
        // appear there. A mixed document keeps the referenced ones.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[^1]: orphan note\n\nbody"),
            "<p>body</p>"
        )
        let mixed = MarkdownHTMLExporter.htmlBody(from: "see[^1]\n\n[^1]: used\n[^2]: orphan")
        XCTAssertTrue(mixed.contains("used"), mixed)
        XCTAssertFalse(mixed.contains("orphan"), mixed)
    }

    func testBlockquoteWithBlankLineProducesMultipleParagraphs() {
        // CommonMark example 207: a blank `>` line inside a blockquote ends one
        // paragraph and begins another. The inner-HTML fast path used to fold
        // both into one `<p>` because its block-marker check ignored blank
        // separator lines.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> a\n>\n> b"),
            "<blockquote><p>a</p>\n<p>b</p></blockquote>"
        )
    }

    func testIndentedCodeAbsorbsInternalBlankLines() {
        // Per CommonMark, a blank line between two indented code lines stays
        // part of the same code block — without this, the body would split
        // into two separate <pre spellcheck=\"false\"><code> blocks with content lost.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "    line1\n\n    line2"),
            "<pre spellcheck=\"false\"><code>line1\n\nline2</code></pre>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "    a\n\n\n    b"),
            "<pre spellcheck=\"false\"><code>a\n\n\nb</code></pre>"
        )
    }

    func testIndentedCodeTrailingBlankStaysOutsideTheBlock() {
        // The trailing blank ends the code block; the paragraph that follows
        // is rendered as a separate block.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "    code\n\nparagraph"),
            "<pre spellcheck=\"false\"><code>code</code></pre>\n<p>paragraph</p>"
        )
    }

    func testFencedCodeUsesFirstWordOfInfoStringAsLanguage() {
        // Per CommonMark, the info string is everything after the opening
        // fence but only its first token is the language tag. The rest is
        // arbitrary metadata and must not bleed into the class attribute.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "```ruby class=\"foo\"\nx = 1\n```"),
            "<pre spellcheck=\"false\"><code class=\"language-ruby\">x = <span class=\"hl-number\">1</span></code></pre>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "```python  arg1 arg2\nx = 1\n```"),
            "<pre spellcheck=\"false\"><code class=\"language-python\">x = <span class=\"hl-number\">1</span></code></pre>"
        )
    }

    func testAlertBodyRendersTablesMathAndThematicBreaks() {
        // Tables, `$$` math blocks, and thematic breaks inside an alert body
        // must render as their respective block elements, not flatten into
        // inline `<br>`-joined text.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> | a | b |\n> | --- | --- |\n> | 1 | 2 |"),
            "<blockquote class=\"alert alert-note\"><table><thead><tr><th>a</th><th>b</th></tr></thead><tbody><tr><td>1</td><td>2</td></tr></tbody></table></blockquote>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> $$\n> x = 1\n> $$"),
            "<blockquote class=\"alert alert-note\"><div class=\"math math-block\">\\[x = 1 \\tag{1}\\]</div></blockquote>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> Top\n>\n> ---\n>\n> Bottom"),
            "<blockquote class=\"alert alert-note\"><p>Top</p>\n<hr>\n<p>Bottom</p></blockquote>"
        )
    }

    func testAlertBodyRendersEmbeddedBlockMarkup() {
        // A body that only contains inline content keeps the tight inline form
        // (no <p> wrapper), but a body that opens a list / heading / code
        // fence / nested blockquote renders that block markup inside the alert.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> Body\n> - item 1\n> - item 2"),
            "<blockquote class=\"alert alert-note\"><p>Body</p>\n<ul><li>item 1</li><li>item 2</li></ul></blockquote>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> 1. one\n> 2. two"),
            "<blockquote class=\"alert alert-note\"><ol><li>one</li><li>two</li></ol></blockquote>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> ```\n> code\n> ```"),
            "<blockquote class=\"alert alert-note\"><pre spellcheck=\"false\"><code>code</code></pre></blockquote>"
        )
    }

    func testAlertBodyRendersInlineMarkdown() {
        // Inline formatting in an alert body used to render as literal text.
        let html = MarkdownHTMLExporter.htmlBody(from: "> [!TIP]\n> **strong** advice")
        XCTAssertEqual(
            html,
            "<blockquote class=\"alert alert-tip\"><p><strong>strong</strong> advice</p></blockquote>"
        )
        let withLink = MarkdownHTMLExporter.htmlBody(from: "> [!NOTE]\n> See [link](u)")
        XCTAssertTrue(withLink.contains("<a href=\"u\">link</a>"), withLink)
    }

    func testDuplicateFootnoteDefinitionDoesNotEmitDuplicateIDs() {
        // Keep the first definition when the same label appears twice.
        let html = MarkdownHTMLExporter.htmlBody(from: "[^a]\n\n[^a]: first\n[^a]: second")
        let count = html.components(separatedBy: "id=\"fn:1\"").count - 1
        XCTAssertEqual(count, 1, html)
        XCTAssertTrue(html.contains("first"), html)
        XCTAssertFalse(html.contains("second"), html)
    }

    func testUTF8BOMAtDocumentStartDoesNotBreakHeading() {
        // A UTF-8 BOM that bypassed file-level stripping (e.g. via paste) used
        // to make the first heading classify as a paragraph.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "\u{FEFF}# Heading"),
            "<h1 id=\"heading\">Heading</h1>"
        )
    }

    func testWikilinkTrimsWhitespaceAroundTargetAndAlias() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[[ Page | Label ]]"),
            "<p><a class=\"wikilink\" href=\"Page.html\">Label</a></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[[  spaced  ]]"),
            "<p><a class=\"wikilink\" href=\"spaced.html\">spaced</a></p>"
        )
    }

    func testWikilinkHrefMapping() {
        XCTAssertEqual(MarkdownHTMLExporter.wikilinkHref(from: "Page"), "Page.html")
        XCTAssertEqual(MarkdownHTMLExporter.wikilinkHref(from: "Page#Heading"), "Page.html#Heading")
        XCTAssertEqual(MarkdownHTMLExporter.wikilinkHref(from: "#Heading"), "#Heading")
        XCTAssertEqual(MarkdownHTMLExporter.wikilinkHref(from: "notes/Deep"), "notes/Deep.html")
        XCTAssertEqual(MarkdownHTMLExporter.wikilinkHref(from: "diagram.png"), "diagram.png")
    }

    func testHashtagAcceptsUnicodeLetters() {
        let html = MarkdownHTMLExporter.htmlBody(from: "#中文标签 and #日本語")
        XCTAssertTrue(html.contains("<span class=\"hashtag\">#中文标签</span>"), html)
        XCTAssertTrue(html.contains("<span class=\"hashtag\">#日本語</span>"), html)
        XCTAssertFalse(html.contains("href=\"#tag-"), "hashtags export as styled spans, not dead anchors")
    }

    func testBacktickFenceInfoStringMayNotContainBacktick() {
        // CommonMark: an info string after a backtick fence may not contain
        // backticks, so this line is inline code, not a fence opener.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "```code`fence```"),
            "<p><code spellcheck=\"false\">code`fence</code></p>"
        )
    }

    func testFencedCodeBlockDoesNotDuplicateBodyAsParagraph() {
        // Per-line classification labels content lines as `.paragraph` (the
        // editor needs them); the HTML exporter must render the fenced body
        // exactly once.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "```\nx\n```"),
            "<pre spellcheck=\"false\"><code>x</code></pre>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "```swift\nlet x = 1\n```"),
            "<pre spellcheck=\"false\"><code class=\"language-swift\"><span class=\"hl-keyword\">let</span> x = <span class=\"hl-number\">1</span></code></pre>"
        )
    }

    func testTOCEntryDoesNotProduceNestedAnchor() {
        // A link in a heading must render as plain text in the TOC entry —
        // CommonMark forbids links inside links.
        let html = MarkdownHTMLExporter.htmlBody(from: "[toc]\n\n# H [link](u)")
        XCTAssertTrue(html.contains("<a href=\"#h-link\">H link</a>"), html)
        XCTAssertFalse(html.contains("<a href=\"#h-link\">H <a"), html)
    }

    func testAttributeEscapingPreservesExistingEntities() {
        // `&amp;` in an href used to be re-escaped to `&amp;amp;`.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[a](?x=1&amp;y=2)"),
            "<p><a href=\"?x=1&amp;y=2\">a</a></p>"
        )
        // A bare `&` is still escaped.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[a](?x=1&y=2)"),
            "<p><a href=\"?x=1&amp;y=2\">a</a></p>"
        )
    }

    func testHeadingSlugUsesDisplayTextNotMarkup() {
        // The slug must reflect the displayed heading text — not the link URL.
        XCTAssertTrue(
            MarkdownHTMLExporter.htmlBody(from: "## See [docs](u) here")
                .contains("<h2 id=\"see-docs-here\">")
        )
    }

    func testUndefinedFootnoteReferenceRendersAsLiteral() {
        // A `[^label]` reference with no matching definition would otherwise
        // produce a dangling `<sup>` link; render it as literal text instead.
        let html = MarkdownHTMLExporter.htmlBody(from: "[^undef] reference")
        XCTAssertEqual(html, "<p>[^undef] reference</p>")
    }

    func testForwardFootnoteReferenceResolves() {
        // Reference appears before its definition; pre-pass collects both.
        let html = MarkdownHTMLExporter.htmlBody(from: "ref [^x] later\n\n[^x]: ok")
        XCTAssertTrue(html.contains("<sup id=\"fnref:1:1\">"), html)
    }

    func testLinkTextDoesNotProduceNestedAnchor() {
        // CommonMark forbids links inside links; a URL in link text is plain.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[http://e.com](u)"),
            "<p><a href=\"u\">http://e.com</a></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[see http://x.com here](u)"),
            "<p><a href=\"u\">see http://x.com here</a></p>"
        )
    }

    func testLinkTextKeepsNestedEmphasis() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[**bold**](u)"),
            "<p><a href=\"u\"><strong>bold</strong></a></p>"
        )
    }

    func testMixedDelimiterEmphasisNestsBothWays() {
        // Cross-marker emphasis nesting (underscore wrapping asterisk and vice
        // versa) resolves both ways through the recursive renderer.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "_a *b* c_"),
            "<p><em>a <em>b</em> c</em></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "*a _b_ c*"),
            "<p><em>a <em>b</em> c</em></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**a __b__ c**"),
            "<p><strong>a <strong>b</strong> c</strong></p>"
        )
    }

    func testMixedDelimiterNestingResolves() {
        // A contained span of a different delimiter renders nested, recovered by
        // re-parsing the content (the flat span list drops the inner span).
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**a _b_ c**"),
            "<p><strong>a <em>b</em> c</strong></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[**bold** link](u)"),
            "<p><a href=\"u\"><strong>bold</strong> link</a></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**with `code`**"),
            "<p><strong>with <code spellcheck=\"false\">code</code></strong></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "==mark **b**=="),
            "<p><mark>mark <strong>b</strong></mark></p>"
        )
    }

    func testNonNestedInlineUnchangedByRecursiveRender() {
        // Content without nesting (and with HTML-special characters) renders
        // identically through the recursive path.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "[a < b & c](u)"),
            "<p><a href=\"u\">a &lt; b &amp; c</a></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**bold**"),
            "<p><strong>bold</strong></p>"
        )
    }

    func testLaTeXMathDelimitersAreOptIn() {
        let on = MarkdownSyntaxOptions(latexMathDelimiters: true)
        // With the option on, `\(…\)` renders as inline math and `\[…\]` as
        // LaTeX display math (the block class so MathJax centers it).
        XCTAssertTrue(
            MarkdownHTMLExporter.htmlBody(from: "\\(x=1\\)", syntaxOptions: on)
                .contains("math-inline")
        )
        XCTAssertTrue(
            MarkdownHTMLExporter.htmlBody(from: "\\[E=mc^2\\]", syntaxOptions: on)
                .contains("math-block")
        )
        // Off by default: `\(` / `\[` keep their backslash-escape meaning.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "\\(x=1\\)"),
            "<p>(x=1)</p>"
        )
    }

    func testSameDelimiterEmphasisNests() {
        // Same-marker nesting works via the delimiter-run pairer:
        // `*a **b** c*` and `**a **b** c**` produce nested spans, not literal
        // delimiters with a single inner run.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "*a **b** c*"),
            "<p><em>a <strong>b</strong> c</em></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**a **b** c**"),
            "<p><strong>a <strong>b</strong> c</strong></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "*outer *inner* end*"),
            "<p><em>outer <em>inner</em> end</em></p>"
        )
    }

    func testWhitespaceFlankedEmphasisDelimitersStayLiteral() {
        // CommonMark: an opener cannot be followed by whitespace and a closer
        // cannot be preceded by it, so spaced delimiters are literal text.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "a * b * c"), "<p>a * b * c</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "2 * 3 * 4"), "<p>2 * 3 * 4</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "use _ this _ name"), "<p>use _ this _ name</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "a ** b ** c"), "<p>a ** b ** c</p>")
    }

    func testTightlyFlankedEmphasisStillRenders() {
        // The flanking guard must not break ordinary emphasis/strong.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "*foo bar*"), "<p><em>foo bar</em></p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "**foo bar**"), "<p><strong>foo bar</strong></p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "x *a* y"), "<p>x <em>a</em> y</p>")
    }

    func testEscapedDelimiterInsideEmphasisIsLiteral() {
        // A backslash-escaped delimiter inside emphasis is literal content, so
        // the surrounding emphasis still spans the whole run.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "*a\\*b*"), "<p><em>a*b</em></p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "**a\\*b**"), "<p><strong>a*b</strong></p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "_a\\_b_"), "<p><em>a_b</em></p>")
    }

    func testWhitespaceFlankedStrikethroughAndHighlightStayLiteral() {
        // The same flanking rule applies to strikethrough and the
        // highlight extension: spaced delimiters render as literal text.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "a ~~ b ~~ c"), "<p>a ~~ b ~~ c</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "a == b == c"), "<p>a == b == c</p>")
    }

    func testTightlyFlankedStrikethroughAndHighlightStillRender() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "x ~~strike~~ y"), "<p>x <del>strike</del> y</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "x ==hl== y"), "<p>x <mark>hl</mark> y</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "~~one two three~~"), "<p><del>one two three</del></p>")
    }

    func testAsymmetricMixedMarkerEmphasisProducesNestedSpans() {
        // The closing `***` covers both a `*` em and a `**` strong in one run.
        // The delimiter-run pairer can't split runs, but a dedicated regex
        // pass emits the outer span; the recursive renderer finds the inner.
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**x *y***"),
            "<p><strong>x <em>y</em></strong></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "*x **y***"),
            "<p><em>x <strong>y</strong></em></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "say **outer *inner***!"),
            "<p>say <strong>outer <em>inner</em></strong>!</p>"
        )
    }

    func testEscapedClosingDelimiterLeavesTextLiteral() {
        // When the only candidate closer is escaped there is no emphasis at all.
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "*foo\\*"), "<p>*foo*</p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "_foo\\_"), "<p>_foo_</p>")
    }

    func testInlineHTMLTagsPassThroughOnExport() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "Press <kbd>S</kbd>"),
            "<p>Press <kbd>S</kbd></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "<mark>hi</mark> <ins>x</ins> <samp>y</samp>"),
            "<p><mark>hi</mark> <ins>x</ins> <samp>y</samp></p>"
        )
    }

    func testRubyExportsAsRubyRtElement() {
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "<ruby>漢<rt>かん</rt></ruby>"),
            "<p><ruby>漢<rt>かん</rt></ruby></p>"
        )
    }

    func testRubyReadingIsHTMLEscaped() {
        // The reading is plain annotation text; `<`/`&` in it must be escaped so
        // the exported document stays well-formed.
        let html = MarkdownHTMLExporter.htmlBody(from: "<ruby>x<rt>a&b</rt></ruby>")
        XCTAssertTrue(html.contains("<rt>a&amp;b</rt>"), html)
    }

    func testInlineHTMLTagNotInAllowListIsEscaped() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<script>bad()</script>")
        XCTAssertTrue(html.contains("&lt;script&gt;"), html)
        XCTAssertFalse(html.contains("<script>"), html)
    }

    func testRawHTMLSanitizesMediaURLAttributes() {
        let html = MarkdownHTMLExporter.htmlBody(from: """
        <video poster="javascript:alert(1)" src="movie.mp4"></video>
        <img srcset="safe.png 1x, javascript:alert(2) 2x, data:text/html;base64abc 3x" src="safe.png">
        """)
        XCTAssertTrue(html.contains("poster=\"#\""), html)
        XCTAssertTrue(html.contains("srcset=\"safe.png 1x, # 2x, # 3x\""), html)
        XCTAssertFalse(html.contains("javascript:"), html)
        XCTAssertFalse(html.contains("data:text/html"), html)
    }

    func testUnterminatedDisallowedHTMLTagIsEscaped() {
        let html = MarkdownHTMLExporter.htmlBody(from: "<script")
        XCTAssertTrue(html.contains("&lt;script"), html)
        XCTAssertFalse(html.contains("<script"), html)
    }

    func testBlockMathExportsMathJaxDisplayDelimiters() {
        let html = MarkdownHTMLExporter.htmlBody(from: "$$\nx^2 + y^2\n$$")
        XCTAssertTrue(html.contains("math-block"), html)
        XCTAssertTrue(html.contains("\\["), html)
        XCTAssertTrue(html.contains("\\]"), html)
    }

    func testInlineMathExportsMathJaxInlineDelimiters() {
        let html = MarkdownHTMLExporter.htmlBody(from: "Energy is $E=mc^2$.")
        XCTAssertTrue(html.contains("math-inline"), html)
        XCTAssertTrue(html.contains("\\("), html)
        XCTAssertTrue(html.contains("\\)"), html)
    }

    func testDocumentWithMathInjectsMathJaxScript() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "$$\na+b\n$$", title: "T")
        XCTAssertTrue(html.contains("MathJax"), html)
        XCTAssertTrue(html.contains("cdn.jsdelivr.net/npm/mathjax"), html)
    }

    func testDocumentWithoutMathOmitsMathJaxScript() {
        let html = MarkdownHTMLExporter.htmlDocument(from: "# Just text\n\nNo math here.", title: "T")
        XCTAssertFalse(html.contains("MathJax"), html)
        XCTAssertFalse(html.contains("mathjax"), html)
    }

    func testMathDetectionRespectsInlineMathPreference() {
        let off = MarkdownSyntaxOptions(highlight: true, inlineMath: false, footnotes: true)
        XCTAssertFalse(MarkdownHTMLExporter.documentContainsMath("price is $5", syntaxOptions: off))
        XCTAssertTrue(MarkdownHTMLExporter.documentContainsMath("$$\nx\n$$", syntaxOptions: off))
    }
}

/// Output-validity regressions from the round-3 export review: duplicate
/// element ids and slug collisions break fragment navigation in the
/// exported document.
final class MarkdownHTMLExporterIdentifierTests: XCTestCase {
    func testTwiceReferencedFootnoteGetsDistinctReferenceIds() {
        let html = MarkdownHTMLExporter.htmlBody(from: "a[^1] b[^1]\n\n[^1]: note\n")
        XCTAssertTrue(html.contains("id=\"fnref:1:1\""))
        XCTAssertTrue(html.contains("id=\"fnref:1:2\""), "the second reference gets its own id")
        XCTAssertEqual(html.components(separatedBy: "id=\"fnref:1:1\"").count - 1, 1)
    }

    func testHeadingSlugDedupeChecksTheFinalAssignedSet() {
        let html = MarkdownHTMLExporter.htmlBody(from: "## Setup 1\n\n## Setup\n\n## Setup\n")
        XCTAssertEqual(
            html.components(separatedBy: "id=\"setup-1\"").count - 1, 1,
            "the literal 'Setup 1' heading and the deduped second 'Setup' must not collide: \(html)"
        )
        XCTAssertTrue(html.contains("id=\"setup-2\""))
    }

    func testTextBelowAnItemStaysInThatItem() {
        for (source, expected) in [
            ("9. a\n10. b\n\n   c\n", "<ol start=\"9\"><li><p>a</p></li><li><p>b</p><p>c</p></li></ol>"),
            ("- a\n1. b\n  c\n", "<ul><li>a</li></ul><ol><li>b\nc</li></ol>"),
            ("- a\n  - b\n\n  c\n", "<ul><li><p>a</p><ul><li>b</li></ul><p>c</p></li></ul>")
        ] {
            XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: source), expected, source)
        }
    }
}
