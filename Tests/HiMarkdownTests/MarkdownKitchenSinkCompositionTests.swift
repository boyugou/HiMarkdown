import AppKit
@testable import MarkdownExport
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// End-to-end guard over a document that combines many constructs at once, so a
/// regression in how features compose (not just in isolation) is caught. Holds
/// the core invariants: the renderer preserves source byte-for-byte, and both
/// exporters produce output without trapping. `@MainActor` because math routes
/// through the main-actor MathJax path.
@MainActor
final class MarkdownKitchenSinkCompositionTests: XCTestCase {
    private let document = """
    # Title with **bold** and a www.example.com link

    Intro paragraph that is hard-wrapped
    across two source lines, ending in a bare URL https://example.com.

    [toc]

    ## Lists

    - top
      - nested
      - second nested
    - loose item one

    - loose item two

    3. starts at three
    4. and continues

    - [ ] open task
      - [x] nested done

    ## Quote and table

    > # Quoted heading
    > with a [link](https://e.com) and email a@b.com

    | left | right | fmt |
    | :--- | ----: | --- |
    | a \\| b | 2 | **x** |

    ## Code and math

    ```go
    func main() { println("hi") }
    ```

    Inline $\\frac{a}{b}$ and block:

    $$
    \\begin{align} x &= y \\\\ a &= b \\end{align}
    $$

    ```mermaid
    graph TD; A-->B;
    ```

    Term
    : Definition with `code`

    Footnote ref[^1] and 中文 word count 你好世界。

    [^1]: footnote body
    """

    func testRendererPreservesSource() {
        let rendered = MarkdownAttributeRenderer().render(document, width: 800, activeRanges: [])
        XCTAssertEqual(rendered.string, document)
    }

    func testHTMLExportComposesEveryConstruct() {
        let html = MarkdownHTMLExporter.htmlDocument(from: document, title: "Kitchen Sink")
        // A representative assertion per feature touched this session.
        XCTAssertTrue(html.contains("<h1 id=\"title-with-bold-"), "heading slug")
        XCTAssertTrue(html.contains("<nav class=\"toc\">"), "toc")
        // Outer list is loose (blank between "loose item one/two"), so its items
        // are <p>-wrapped; the nested sublist has no internal blank and stays tight.
        XCTAssertTrue(html.contains("<ul><li><p>top</p><ul><li>nested</li>"), "loose outer, tight nested list")
        XCTAssertTrue(html.contains("<ol start=\"3\">"), "ordered start")
        XCTAssertTrue(html.contains("task-list"), "task list")
        XCTAssertTrue(html.contains("<blockquote><h1"), "block content in quote")
        XCTAssertTrue(html.contains(">a | b<"), "escaped pipe cell")
        XCTAssertTrue(html.contains("<td><strong>x</strong></td>"), "inline markup in cell")
        XCTAssertTrue(html.contains("href=\"http://www.example.com\""), "www autolink")
        XCTAssertTrue(html.contains("href=\"https://example.com\""), "bare url")
        XCTAssertTrue(html.contains("href=\"mailto:a@b.com\""), "email autolink")
        XCTAssertTrue(html.contains("language-go"), "go code block")
        XCTAssertTrue(html.contains("mermaid.esm.min.mjs"), "mermaid loader")
        XCTAssertTrue(html.contains("class=\"mermaid\">"), "mermaid block")
        XCTAssertTrue(html.contains("<dl><dt>Term</dt>"), "definition list")
        XCTAssertTrue(html.contains("class=\"footnotes\""), "footnotes")
        XCTAssertTrue(html.contains("class=\"math math-inline\""), "inline math")
        XCTAssertTrue(html.contains("class=\"math math-block\""), "block math")
    }

    func testRTFExportDoesNotTrap() {
        XCTAssertNotNil(MarkdownRTFExporter.rtfData(from: document))
    }
}
