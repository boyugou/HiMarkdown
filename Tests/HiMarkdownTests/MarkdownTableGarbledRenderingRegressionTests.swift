import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Regression for a user-reported table that rendered as overlapping garbled
/// text in the editor. The cells include backtick code spans, italics
/// (`*` and `_`), and a unicode arrow. The parser must split each row on the
/// top-level `|`s (not on the `|` inside a code span — though this fixture
/// has none) and the image renderer must allocate per-row Y space so cell text
/// does not stack on the same line.
@MainActor
final class MarkdownTableGarbledRenderingRegressionTests: XCTestCase {
    private let source = """
    | If the value changes per invocation... | BT Pattern | Anti-pattern |
    |---|---|---|
    | Text typed into an input | `action(type, value=data.X)` | Hardcoded string in BT |
    | Which item to pick from a group | `action(select, value=data.X)` on group selector | Fixed selector for one item |
    | How many times to click a button | `while_loop` + `extract` comparing `bb.*` to `data.*` | N hardcoded click nodes |
    | Which state to navigate to | `while_loop` + `extract` + condition | Fixed number of "next" clicks |
    | Whether to take a branch | `if` or `selector` with condition | Always/never executing |
    | Multiple items to process in order | `for_loop` over `data.*` list | Copy-pasted repeated nodes |
    """

    func testParserEmitsOneHeaderOneSeparatorAndSixDataRows() {
        let parser = MarkdownParser()
        let parsed = parser.parse(source)
        let kinds = parsed.blocks.map { String(describing: $0.kind) }
        let headers = parsed.blocks.filter { $0.kind == .tableHeaderRow }
        let separators = parsed.blocks.filter { $0.kind == .tableSeparatorRow }
        let data = parsed.blocks.filter { $0.kind == .tableDataRow }
        XCTAssertEqual(headers.count, 1, "exactly one header; got block kinds: \(kinds)")
        XCTAssertEqual(separators.count, 1, "exactly one separator; got block kinds: \(kinds)")
        XCTAssertEqual(data.count, 6, "six data rows; got block kinds: \(kinds)")
    }

    func testTableBlockParserExtractsSevenRowsOfThreeCellsEach() {
        guard let block = MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: 0, allowHeaderless: false)
        else {
            XCTFail("table block did not parse"); return
        }
        // Header + separator + 6 data rows.
        XCTAssertEqual(block.cells.count, 8, "expected 8 source rows, got \(block.cells.count)")
        for (i, row) in block.cells.enumerated() {
            XCTAssertEqual(row.count, 3, "row \(i) should have 3 cells, got \(row.count): \(row)")
        }
    }

    /// Reproduces the precise document shape from the screenshot: a paragraph
    /// line directly above the table with no blank line separating them. CommonMark
    /// allows Markdown pipe tables here, but a naive parser can lazily absorb the table's
    /// header line into the preceding paragraph and degrade the rest of the rows.
    func testTableImmediatelyAfterParagraphStillParses() {
        let withParagraphAbove = """
        Classify each interaction for generalization:
        \(source)

        Step 3: Find and verify selectors
        """
        let parsed = MarkdownParser().parse(withParagraphAbove)
        let kinds = parsed.blocks.map { "\($0.kind)" }
        let headers = parsed.blocks.filter { $0.kind == .tableHeaderRow }
        let dataRows = parsed.blocks.filter { $0.kind == .tableDataRow }
        XCTAssertEqual(headers.count, 1, "table should still parse — got blocks: \(kinds)")
        XCTAssertEqual(dataRows.count, 6, "six data rows — got: \(kinds)")
    }

    func testEndToEndRendererProducesImageWithVerticallySeparatedRows() {
        // Drives the real renderer the editor uses, including inline-span markup
        // collapse (`` `…` ``, *…*) and the maxWidth=680 attachment scale.
        let renderer = MarkdownAttributeRenderer()
        let document = MarkdownParser().parse(source)
        let plan = renderer.tableGridPlan(
            blocks: document.blocks, source: source,
            visibilityPolicy: MarkupVisibilityPolicy(activeRanges: []),
            restrictedTo: NSRange?.none
        )
        let entry = plan.attachmentByHeaderLocation.values.first
        XCTAssertNotNil(entry, "grid image was not produced")
        guard let image = entry?.content.image else { return }
        // 7 rendered rows; even after width-scale-down to 680, the image must be
        // tall enough that each row gets at least ~8 vertical points.
        XCTAssertGreaterThan(
            image.size.height,
            56,
            "image height \(image.size.height) too short for 7 rows; width=\(image.size.width)"
        )
        // Aspect should not be wildly off — sanity check.
        XCTAssertLessThan(
            image.size.width / image.size.height,
            30,
            "image is implausibly wide-and-short: \(image.size)"
        )

        // Drive the real glyph sizing the editor uses: when scaled to
        // maxWidth 680, each rendered row should still have at least ~10
        // vertical points of space. The grid is a manual block-image glyph
        // (see MarkdownGlyphOverlay / blockImageDrawSize); the carrier line
        // reserves this height.
        let drawSize = MarkdownAttributeRenderer().blockImageDrawSize(image: image, maxWidth: 680)
        let perRow = drawSize.height / 7
        XCTAssertGreaterThan(
            perRow,
            10,
            "per-row glyph space too small (\(perRow)pt) — table would render as overlapping text. drawSize=\(drawSize), imageSize=\(image.size)"
        )
    }

    func testGridImageHeightLeavesRoomForAllRows() {
        guard let block = MarkdownTableEditor.parseTableBlock(text: source, cursorLocation: 0, allowHeaderless: false)
        else {
            XCTFail("table block did not parse"); return
        }
        // tableGridImage skips the separator (cells[1]); the renderer thus gets
        // header + 6 data rows = 7 rendered rows.
        let renderedRows: [[NSAttributedString]] = ([block.cells[0]] + block.cells.dropFirst(2)).map { row in
            row.map { NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: 14)]) }
        }
        guard let image = MarkdownTableImageRenderer.image(
            rows: renderedRows,
            alignments: [.none, .none, .none],
            style: .init(gridColor: .gray, headerFill: .lightGray)
        ) else {
            XCTFail("image not produced"); return
        }
        // 7 rows at >= 14pt + 12pt vertical padding → at least 7 * 20 ≈ 140pt.
        XCTAssertGreaterThan(image.size.height, 130, "image too short for 7 rows: \(image.size)")
        XCTAssertEqual(renderedRows.count, 7)
    }

    func testHTMLExportProducesSevenRowsAndThreeColumns() {
        let html = MarkdownHTMLExporter.htmlBody(from: source)
        // tbody must have six rows, one per data line.
        let tbodyRows = html.components(separatedBy: "<tr>").count - 1
        XCTAssertEqual(tbodyRows, 7, "1 header + 6 data rows; got HTML: \(html)")
        // Each row must end with three <td> or three <th>.
        let cellsInLastRow = html.components(separatedBy: "</td>").count - 1
        XCTAssertGreaterThanOrEqual(cellsInLastRow, 6 * 3, "every data row should have 3 td cells")
    }
}
