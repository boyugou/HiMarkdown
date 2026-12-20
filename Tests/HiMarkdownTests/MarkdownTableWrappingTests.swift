import MarkdownRender
import PlatformKit
import XCTest

/// Compiled into both the macOS and iOS test targets: the grid measures and
/// draws through the platform's native text layout, including fallback breaks.
@MainActor
final class MarkdownTableWrappingTests: XCTestCase {
    private func cell(_ text: String) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [.font: PlatformFont.monospacedSystemFont(ofSize: 16, weight: .regular)]
        )
    }

    private func layout(
        _ cell: NSAttributedString,
        width: CGFloat,
        alignment: NSTextAlignment = .left
    ) -> (ranges: [NSRange], rects: [CGRect], height: CGFloat) {
        let storage = NSTextStorage(attributedString: MarkdownTableGridLayout.wrappedCell(cell, alignment: alignment))
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var ranges: [NSRange] = []
        var rects: [CGRect] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(
            location: 0,
            length: manager.numberOfGlyphs
        )) { _, used, _, glyphs, _ in
            ranges.append(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            rects.append(used)
        }
        return (ranges, rects, manager.usedRect(for: container).height)
    }

    func testWrappingPreservesRunsAndLeavesTheOriginalCellUntouched() throws {
        let original = NSMutableAttributedString(attributedString: cell("abc"))
        original.addAttribute(.underlineStyle, value: 1, range: NSRange(location: 1, length: 1))
        let wrapped = MarkdownTableGridLayout.wrappedCell(original, alignment: .right)
        XCTAssertNil(original.attribute(.paragraphStyle, at: 0, effectiveRange: nil))
        let style = try XCTUnwrap(wrapped.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertEqual(style.alignment, .right)
        XCTAssertNil(wrapped.attribute(.underlineStyle, at: 0, effectiveRange: nil))
        XCTAssertEqual(wrapped.attribute(.underlineStyle, at: 1, effectiveRange: nil) as? Int, 1)
        original.replaceCharacters(in: NSRange(location: 0, length: 1), with: "Z")
        XCTAssertEqual(wrapped.string, "abc")
    }

    func testOrdinaryWordsStayWholeWhenTheyFitAColumn() {
        let text = cell("Alpha Beta Gamma Delta")
        let width = cell("123456789").size().width + 1
        for alignment: NSTextAlignment in [.left, .center, .right] {
            let result = layout(text, width: width, alignment: alignment)
            let lines = result.ranges
                .map { (text.string as NSString).substring(with: $0).trimmingCharacters(in: .whitespaces) }
            XCTAssertEqual(lines, ["Alpha", "Beta", "Gamma", "Delta"])
        }
    }

    func testLongTokensAndMultilingualTextFitWithoutLosingCharacters() {
        let examples = [
            String(repeating: "abcdefghij", count: 7),
            "https://example.com/" + String(repeating: "verylongpath", count: 6),
            "中文表格应该自然换行，文字不能丢失。中英文 mixed text 保持完整。",
            "Cafe\u{301} 👩🏽‍💻 family 👨‍👩‍👧‍👦 中文 👩🏽‍💻 end"
        ]
        for source in examples {
            let text = cell(source)
            let boundaries = Set(source.indices.map { $0.utf16Offset(in: source) } + [source.utf16.count])
            for width: CGFloat in [48, 96, 170] {
                let result = layout(text, width: width)
                XCTAssertGreaterThan(result.ranges.count, 1)
                XCTAssertEqual(result.ranges.map { (source as NSString).substring(with: $0) }.joined(), source)
                for (range, rect) in zip(result.ranges, result.rects) {
                    XCTAssertTrue(boundaries.contains(range.location), "line starts at a grapheme boundary")
                    XCTAssertTrue(boundaries.contains(NSMaxRange(range)), "line ends at a grapheme boundary")
                    XCTAssertGreaterThanOrEqual(rect.minX, -0.5)
                    XCTAssertLessThanOrEqual(rect.maxX, width + 0.5, "\(source) at width \(width)")
                }
            }
        }
    }

    func testMeasuredRowsContainTheDrawnLinesAndKeepHitTestingAligned() throws {
        let rows = [
            [cell("Name"), cell("Value")],
            [cell("Alpha Beta Gamma Delta Epsilon"), cell("1")],
            [cell("中文与 English words 混合排版"), cell("2")],
            [cell(String(repeating: "longtoken", count: 8)), cell("3")]
        ]
        for target: CGFloat in [180, 300, 620] {
            let grid = try XCTUnwrap(MarkdownTableGridLayout.measure(rows: rows, targetWidth: target))
            for (rowIndex, row) in rows.enumerated() {
                let drawnHeight = row.enumerated().map { column, cell in
                    layout(cell, width: grid.columnWidths[column] - grid.cellPadX * 2).height
                }.max() ?? 0
                XCTAssertGreaterThanOrEqual(grid.rowHeights[rowIndex] - grid.cellPadY * 2, drawnHeight - 0.5)
                XCTAssertLessThanOrEqual(grid.rowHeights[rowIndex] - grid.cellPadY * 2, drawnHeight + 1)
                for column in row.indices {
                    let rect = try XCTUnwrap(grid.cellRect(row: rowIndex, column: column))
                    for y in [rect.minY + 1, rect.midY, rect.maxY - 1] {
                        let hit = try XCTUnwrap(grid.cell(at: CGPoint(x: rect.midX, y: y)))
                        XCTAssertEqual(hit.row, rowIndex)
                        XCTAssertEqual(hit.column, column)
                    }
                }
            }
        }
    }

    func testTableRasterizationBenchmark() throws {
        guard ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1" else {
            throw XCTSkip("Set HIMARKDOWN_RUN_BENCHMARKS=1 to measure table rasterization.")
        }
        let renderer = MarkdownAttributeRenderer()
        var cells = [["Name", "Notes", "Value"], ["---", "---", "---:"]]
        for row in 0..<12 {
            cells.append([
                "Item \(row)",
                "Readable table content with ordinary words, 中文 and a longtokenwithoutspacesforwrapping.",
                "\(row)"
            ])
        }
        var revision = 0
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: options) {
            for _ in 0..<10 {
                cells[2][0] = "Revision \(revision)"
                revision += 1
                XCTAssertNotNil(renderer.tableGridImage(
                    cells: cells,
                    alignments: [.left, .left, .right],
                    contentWidth: 480
                ))
            }
        }
    }
}
