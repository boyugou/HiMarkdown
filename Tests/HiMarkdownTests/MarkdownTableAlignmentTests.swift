import XCTest
@testable import MarkdownExport
import AppKit
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTableAlignmentTests: XCTestCase {
    private func tableBlocks(_ source: String) -> [MarkdownBlock] {
        MarkdownParser().parse(source).blocks.filter {
            $0.kind == .tableHeaderRow || $0.kind == .tableDataRow
        }
    }

    func testSeparatorColonsParseToAlignments() {
        let source = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| a | b | c |"
        let header = tableBlocks(source).first { $0.kind == .tableHeaderRow }

        XCTAssertEqual(header?.columnAlignments, [.left, .center, .right])
    }

    func testSingleDashColumnIsNoneAlignment() {
        let source = "| A |\n| --- |\n| x |"
        let header = tableBlocks(source).first { $0.kind == .tableHeaderRow }

        XCTAssertEqual(header?.columnAlignments, [.none])
    }

    func testHeaderAndDataRowsShareAlignmentArray() {
        let source = "| L | C | R |\n| :-- | :-: | --: |\n| a | b | c |\n| d | e | f |"
        let rows = tableBlocks(source)

        XCTAssertEqual(rows.count, 3)
        for row in rows {
            XCTAssertEqual(row.columnAlignments, [.left, .center, .right])
        }
    }

    func testMalformedSeparatorDefaultsToNone() {
        // No colons anywhere -> all columns default to none.
        let source = "| A | B | C |\n| --- | ---- | -- |\n| 1 | 2 | 3 |"
        let header = tableBlocks(source).first { $0.kind == .tableHeaderRow }

        XCTAssertEqual(header?.columnAlignments, [.none, .none, .none])
    }

    func testMismatchedHeaderAndSeparatorColumnCountsDoNotFormHeadedTable() {
        let source = "| A | B |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let document = MarkdownParser().parse(source)

        XCTAssertFalse(
            document.blocks.contains { $0.kind == .tableHeaderRow },
            "a headed table requires the header row and separator row to declare the same number of columns"
        )
    }

    func testDataRowWithFewerCellsDoesNotCrash() {
        let source = "| A | B | C |\n| :-- | :-: | --: |\n| only-one |"
        let document = MarkdownParser().parse(source)
        let dataRow = document.blocks.first { $0.kind == .tableDataRow }

        // Alignment array still describes all three declared columns.
        XCTAssertEqual(dataRow?.columnAlignments, [.left, .center, .right])

        // Rendering the row must not crash despite the cell/column mismatch,
        // and the source text must remain byte-for-byte unchanged.
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        XCTAssertEqual(rendered.string, source)
    }

    func testCenterColumnGetsCenterParagraphAlignment() {
        // Per-column paragraph alignment styles the editable pipe source, shown
        // when the grid cannot fit its available width.
        let source = "| L | C | R |\n| :-- | :-: | --: |\n| a | bb | c |"
        let rendered = MarkdownAttributeRenderer().render(source, width: 5008)
        let centerLocation = (source as NSString).range(of: "bb").location

        let style = rendered.attribute(
            .paragraphStyle, at: centerLocation, effectiveRange: nil
        ) as? NSParagraphStyle
        XCTAssertEqual(style?.alignment, .center)
    }

    func testNoneColumnStaysNaturalAndDoesNotInheritNeighbors() {
        // Left, none, right: the middle column has no colons and must default
        // to natural rather than inheriting the left column's alignment.
        let source = "| L | M | R |\n| :-- | --- | --: |\n| a | mid | c |"
        let rendered = MarkdownAttributeRenderer().render(source, width: 5008)
        let midLocation = (source as NSString).range(of: "mid").location

        let style = rendered.attribute(
            .paragraphStyle, at: midLocation, effectiveRange: nil
        ) as? NSParagraphStyle
        XCTAssertEqual(style?.alignment, .natural)
    }

    func testHTMLExportEmitsTextAlignStyles() {
        let source = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| a | b | c |"
        let html = MarkdownHTMLExporter.htmlBody(from: source)

        XCTAssertTrue(html.contains("text-align:center"), html)
        XCTAssertTrue(html.contains("text-align:right"), html)
        XCTAssertTrue(html.contains("text-align:left"), html)
    }

    func testHTMLExportOmitsStyleForNoneColumns() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let html = MarkdownHTMLExporter.htmlBody(from: source)

        XCTAssertFalse(html.contains("text-align"), html)
    }
}
