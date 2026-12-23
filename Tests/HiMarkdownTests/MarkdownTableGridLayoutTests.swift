import AppKit
import PlatformKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The pure grid geometry shared by the table image renderer and the in-place
/// cell editor: column/row measurement, cell rects, and point hit-testing.
final class MarkdownTableGridLayoutTests: XCTestCase {
    private func cell(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])
    }

    private func grid() -> [[NSAttributedString]] {
        [
            [cell("Name"), cell("Score")],
            [cell("Alpha"), cell("10")],
            [cell("Beta"), cell("200")]
        ]
    }

    func testMeasureProducesOneRowPerDisplayRowAndColumn() throws {
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 0))
        XCTAssertEqual(layout.rowCount, 3)
        XCTAssertEqual(layout.columnCount, 2)
        XCTAssertGreaterThan(layout.totalWidth, 0)
        XCTAssertGreaterThan(layout.totalHeight, 0)
    }

    func testTargetWidthExpandsColumnsToFill() throws {
        let natural = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 0))
        let wide = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 600))
        XCTAssertGreaterThan(wide.totalWidth, natural.totalWidth)
        XCTAssertEqual(wide.totalWidth, 600 + wide.border, accuracy: 1.0, "columns expand to fill the target")
    }

    func testNarrowTargetShrinksAndWrapsWideCellsInsteadOfOverflowing() throws {
        let longText = "This is a long sentence that does not fit on a single line in a narrow column"
        let wideGrid: [[NSAttributedString]] = [
            [cell("Topic"), cell("Detail")],
            [cell("A"), cell(longText)]
        ]
        let natural = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: wideGrid, targetWidth: 0))
        let target: CGFloat = 240
        let fitted = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: wideGrid, targetWidth: target))

        // The grid fits the narrow target rather than keeping its wide natural
        // width (small slack for the per-column minimum-width floor).
        XCTAssertLessThan(natural.totalWidth, 5000)
        XCTAssertGreaterThan(natural.totalWidth, target * 1.5, "the natural grid is far wider than the target")
        XCTAssertLessThanOrEqual(fitted.totalWidth, target + 4 * MarkdownTableGridLayout.minShrunkContentWidth)
        // The long cell wraps, so its row is taller than the single-line natural row.
        XCTAssertGreaterThan(fitted.rowHeights[1], natural.rowHeights[1])
    }

    func testNarrowGridPreservesShortWordsAndGivesProseTheMostSpace() throws {
        func styled(_ text: String, weight: NSFont.Weight = .regular) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 17, weight: weight)])
        }
        let heading = styled("Observation", weight: .semibold)
        let bold = styled("Calibrated", weight: .bold)
        let count = styled("Count", weight: .semibold)
        let note = styled("This longer note wraps when the window is narrow.")
        let rows = [
            [styled("Station", weight: .semibold), heading, count],
            [styled("North pool"), bold, styled("8")],
            [styled("A long location name"), note, styled("17")],
            [styled("Outer ledge"), styled("Check the spare camera."), styled("9")]
        ]

        let fitted = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: rows, targetWidth: 280))
        let padding = 2 * fitted.cellPadX
        let detailWidth = fitted.columnWidths[1] - padding
        XCTAssertEqual(fitted.totalWidth, 280 + fitted.border, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(detailWidth, ceil(heading.size().width))
        XCTAssertGreaterThanOrEqual(detailWidth, ceil(bold.size().width))
        XCTAssertEqual(fitted.columnWidths[2] - padding, ceil(count.size().width), accuracy: 0.01)
        XCTAssertGreaterThan(fitted.columnWidths[1], fitted.columnWidths[0])
        let singleLineHeight = MarkdownTableGridLayout.cellContentHeight(styled("note"), width: 200)
        let noteHeight = MarkdownTableGridLayout.cellContentHeight(note, width: detailWidth)
        XCTAssertLessThan(noteHeight, singleLineHeight * 6.5)
    }

    func testUnbrokenIdentifierDoesNotCrowdOutReadableColumns() throws {
        let rows = [
            [cell("Station"), cell("Reference"), cell("Observation")],
            [cell("North"), cell(String(repeating: "W", count: 90)), cell("Water rises quickly near the shore.")]
        ]
        let fitted = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: rows, targetWidth: 275))
        XCTAssertEqual(fitted.totalWidth, 275 + fitted.border, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(fitted.columnWidths[2] - 2 * fitted.cellPadX, ceil(rows[0][2].size().width))
        XCTAssertGreaterThan(fitted.rowHeights[1], fitted.rowHeights[0])
    }

    func testAProtectedSegmentDoesNotCauseASuddenColumnJumpOnResize() throws {
        let token = cell("Uninterrupted")
        let rows = [
            [cell("Name"), cell("Observation")],
            [token, cell("The observation notes wrap several times in a narrow window.")],
            [cell("Several short words can share an entire line."), cell("The north shore is quieter.")]
        ]
        let threshold = 2 * ceil(token.size().width) + 24
        let before = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: rows, targetWidth: threshold - 0.5))
        let after = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: rows, targetWidth: threshold + 0.5))
        XCTAssertEqual(before.columnWidths[1], after.columnWidths[1], accuracy: 4)
    }

    private func rows(_ texts: [[String]]) -> [[NSAttributedString]] { texts.map { $0.map(cell) } }

    private var months: [[NSAttributedString]] {
        rows([
            ["Site", "January", "February", "March", "April", "May", "June", "July", "August", "Total"],
            ["Outer ledge", "412", "388", "405", "431", "420", "444", "502", "497", "13499"]
        ])
    }

    /// The width a column has for text, for the widest of `words` in it.
    private func assertWhole(
        _ words: [String], column: Int, in layout: MarkdownTableGridLayout, line: UInt = #line
    ) {
        for word in words {
            XCTAssertGreaterThanOrEqual(
                layout.columnWidths[column] - 2 * layout.cellPadX, ceil(cell(word).size().width) - 0.01, word,
                line: line
            )
        }
    }

    func testAGridGetsALittleSmallerBeforeWordsAndNumbersBreak() throws {
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: months, targetWidth: 440))
        for column in 0..<layout.columnCount {
            let words = months.flatMap { $0[column].string.components(separatedBy: " ") }
            assertWhole(words, column: column, in: layout)
        }
        XCTAssertGreaterThan(layout.totalWidth, 441)
        XCTAssertLessThanOrEqual(layout.totalWidth, 440 * 14 / 11 + 1, "14 pt text is never drawn smaller than 11 pt")
    }

    func testTextThatIsSmallAlreadyKeepsItsSize() throws {
        let small = months.map { $0.map {
            NSAttributedString(string: $0.string, attributes: [.font: NSFont.systemFont(ofSize: 11)])
        } }
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: small, targetWidth: 420))
        XCTAssertEqual(layout.totalWidth, 420 + layout.border, accuracy: 0.01)
    }

    func testALongIdentifierBreaksAndDoesNotMakeTheGridSmaller() throws {
        let table = rows([
            ["Name", "Default", "Description"],
            ["maximumNumberOfSimultaneousConnections", "64", "Connections that may be open at the same time."]
        ])
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: table, targetWidth: 320))
        XCTAssertEqual(layout.totalWidth, 320 + layout.border, accuracy: 0.01)
        assertWhole(["Default", "64"], column: 1, in: layout)
        assertWhole(["Description", "Connections"], column: 2, in: layout)
    }

    func testDatesAndShortValuesStayOnOneLineBesideProse() throws {
        let table = rows([
            ["Date", "Storage", "Notes"],
            ["2026-03-14", "256 GB", "Strong wind from the west, visibility poor after noon and in the evening."]
        ])
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: table, targetWidth: 260))
        XCTAssertEqual(layout.totalWidth, 260 + layout.border, accuracy: 0.01)
        assertWhole(["2026-03-14"], column: 0, in: layout)
        assertWhole(["256 GB"], column: 1, in: layout)
        XCTAssertGreaterThan(layout.columnWidths[2], layout.columnWidths[1])
    }

    func testChineseColumnsKeepLinesOfSeveralCharacters() throws {
        let table = rows([
            ["日期", "观测站", "物种", "数量", "温度", "备注"],
            ["2026-03-14", "北侧潮池", "银鸥", "1213", "11.4 °C", "西风较强，中午以后能见度变差。"]
        ])
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: table, targetWidth: 340))
        for (column, text) in ["日期", "观测站", "物种", "1213", "11.4 °C", "西风较强"].enumerated() {
            assertWhole([text], column: column, in: layout)
        }
    }

    func testColumnsChangeSmoothlyWhileTheWindowIsResized() throws {
        let tables = [months, rows([
            ["Name", "Type", "Notes"],
            ["timeoutIntervalForRequest", "TimeInterval", "Seconds to wait for more data, 2026-03-14."],
            ["x", "Int", "表格应该自然换行，文字不能丢失。"]
        ])]
        for table in tables {
            var previous: MarkdownTableGridLayout?
            for target in stride(from: CGFloat(160), to: 900, by: 1) {
                let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: table, targetWidth: target))
                if let previous {
                    for (old, new) in zip(previous.columnWidths, layout.columnWidths) {
                        XCTAssertEqual(old, new, accuracy: 6, "at \(target)")
                    }
                }
                previous = layout
            }
        }
    }

    func testAGridDrawnSmallerHasThePixelsOfItsPlace() throws {
        let renderer = MarkdownAttributeRenderer()
        let cells = [months[0].map(\.string), months[0].map { _ in "---" }, months[1].map(\.string)]
        let image = try XCTUnwrap(renderer.tableGridImage(cells: cells, alignments: [], contentWidth: 440))
        XCTAssertGreaterThan(image.size.width, 450)
        let bitmap = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(CGFloat(bitmap.width), 440 * PlatformScreen.mainScale, accuracy: 1)
    }

    func testCellRectsTileWithoutOverlap() throws {
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 0))
        let header0 = try XCTUnwrap(layout.cellRect(row: 0, column: 0))
        let header1 = try XCTUnwrap(layout.cellRect(row: 0, column: 1))
        let data0 = try XCTUnwrap(layout.cellRect(row: 1, column: 0))

        // Column 1 sits immediately right of column 0.
        XCTAssertEqual(header1.minX, header0.maxX, accuracy: 0.01)
        // Row 1 sits immediately below row 0.
        XCTAssertEqual(data0.minY, header0.maxY, accuracy: 0.01)
        XCTAssertNil(layout.cellRect(row: 9, column: 0))
        XCTAssertNil(layout.cellRect(row: 0, column: 9))
    }

    func testBottomRightEdgePointResolvesToLastCell() throws {
        // The cell editor clamps an edge click to `totalWidth/Height - 1`; that
        // clamped point must resolve to the last cell so an edge click opens a
        // cell instead of falling through and reverting the grid to source.
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 0))
        let edge = NSPoint(x: layout.totalWidth - 1, y: layout.totalHeight - 1)
        let hit = try XCTUnwrap(layout.cell(at: edge))
        XCTAssertEqual(hit.row, layout.rowCount - 1)
        XCTAssertEqual(hit.column, layout.columnCount - 1)
    }

    func testMeasureReturnsNilWhenTableExceedsTheSizeCap() {
        // Each row is one body line tall, so enough rows push totalHeight past
        // the renderer's 5000pt cap. A nil layout signals the caller to leave
        // the table as editable source rather than concealing it.
        let header = [cell("Name"), cell("Score")]
        let body = Array(repeating: [cell("Alpha"), cell("10")], count: 300)
        let tall = [header] + body
        XCTAssertNil(MarkdownTableGridLayout.measure(rows: tall, targetWidth: 0))

        // A handful of rows stays well under the cap and measures normally.
        let short = [header] + Array(body.prefix(3))
        XCTAssertNotNil(MarkdownTableGridLayout.measure(rows: short, targetWidth: 0))
    }

    func testSharedDividersAndOuterHalfBordersMatchCellFrames() throws {
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 333))
        for row in 0..<layout.rowCount {
            for column in 0..<layout.columnCount {
                let cell = try XCTUnwrap(layout.cellRect(row: row, column: column))
                for point in [cell.origin, CGPoint(x: cell.maxX.nextDown, y: cell.maxY.nextDown)] {
                    let hit = try XCTUnwrap(layout.cell(at: point))
                    XCTAssertEqual(hit.row, row)
                    XCTAssertEqual(hit.column, column)
                }
            }
        }
        XCTAssertEqual(layout.cell(at: .zero)?.row, 0)
        let last = try XCTUnwrap(layout.cell(at: CGPoint(
            x: layout.totalWidth.nextDown,
            y: layout.totalHeight.nextDown
        )))
        XCTAssertEqual(last.row, layout.rowCount - 1)
        XCTAssertEqual(last.column, layout.columnCount - 1)
        XCTAssertNil(layout.cell(at: CGPoint(x: layout.totalWidth, y: 0)))
        XCTAssertNil(layout.cell(at: CGPoint(x: 0, y: layout.totalHeight)))
    }

    func testPointHitTestResolvesToContainingCell() throws {
        let layout = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: grid(), targetWidth: 0))
        let target = try XCTUnwrap(layout.cellRect(row: 1, column: 1))
        let hit = try XCTUnwrap(layout.cell(at: NSPoint(x: target.midX, y: target.midY)))
        XCTAssertEqual(hit.row, 1)
        XCTAssertEqual(hit.column, 1)

        XCTAssertNil(layout.cell(at: NSPoint(x: -5, y: 5)), "points outside the grid resolve to nil")
        XCTAssertNil(layout.cell(at: NSPoint(x: layout.totalWidth + 50, y: 5)))
    }
}
