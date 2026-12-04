import XCTest
@testable import HiMarkdown
@testable import MarkdownRender
@testable import MarkdownCore

/// The table model's block walk must agree with the parser about what is a
/// table line: absorbing an adjacent prose/heading line meant a cell commit
/// rewrote that line as a `| … |` data row in the source.
final class MarkdownTableModelBoundaryTests: XCTestCase {
    func testWalkDownStopsAtEscapedPipeProse() throws {
        let text = "| H | I |\n|---|---|\n| a | b |\nprice is 5 \\| 6\n"
        let cursor = (text as NSString).range(of: "a").location
        let table = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: text, cursorLocation: cursor))
        XCTAssertEqual(table.cells.count, 3, "the escaped-pipe prose line is not a table row")
    }

    func testWalkDownStopsAtHeadingQuoteAndListLines() throws {
        for tail in ["# Results | 2024", "> a | b", "- a | b", "3. a | b"] {
            let text = "| H | I |\n|---|---|\n| a | b |\n\(tail)\n"
            let cursor = (text as NSString).range(of: "a |").location
            let table = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: text, cursorLocation: cursor))
            XCTAssertEqual(table.cells.count, 3, "absorbed: \(tail)")
        }
    }

    func testWalkUpStopsAtPipeBearingHeadingSoTheGridSurvives() throws {
        let text = "## Results | 2024\n| H | I |\n|---|---|\n| a | b |\n"
        let cursor = (text as NSString).range(of: "a |").location
        let table = try XCTUnwrap(
            MarkdownTableModel.parseTableBlock(text: text, cursorLocation: cursor),
            "the walk-up must not absorb the heading and misalign the separator"
        )
        XCTAssertEqual(table.cells.count, 3)
        XCTAssertEqual(table.cells[0], ["H", "I"])
    }

    func testSeparatorAndEscapedPipeRowsStayTableLines() {
        XCTAssertTrue(MarkdownTableModel.isTableRow("|---|:--:|"))
        XCTAssertTrue(MarkdownTableModel.isTableRow("| a \\| b | c |"))
        XCTAssertTrue(MarkdownTableModel.isTableRow("a | b"))
        XCTAssertFalse(MarkdownTableModel.isTableRow("price is 5 \\| 6"))
        XCTAssertFalse(MarkdownTableModel.isTableRow("| |"))
    }

    func testCommentKeepsTheHeaderSeparateFromTheFollowingTable() throws {
        for newline in ["\n", "\r\n"] {
            let text = ["| | |", "<!-- Note -->", "|---|---|", "| a | b |"].joined(separator: newline)
            let blocks = MarkdownParser().parse(text).blocks
            XCTAssertFalse(blocks.contains { $0.kind == .tableHeaderRow })
            let separator = try XCTUnwrap(blocks.first { $0.kind == .tableSeparatorRow })
            let table = try XCTUnwrap(MarkdownTableModel.parseTableBlock(
                text: text, cursorLocation: separator.sourceRange.location, allowHeaderless: true
            ))
            XCTAssertTrue(table.isHeaderless)
            XCTAssertEqual(table.blockRange.location, separator.sourceRange.location)
        }
    }

    func testCommentInterruptsADataRun() throws {
        let text = "| H | I |\n|---|---|\n| a | b |\n<!-- Note -->\n| c | d |"
        let rows = MarkdownParser().parse(text).blocks.filter { $0.kind == .tableDataRow }
        XCTAssertEqual(rows.count, 1)
        let table = try XCTUnwrap(MarkdownTableModel.parseTableBlock(text: text, cursorLocation: 0))
        XCTAssertEqual(table.cells.last, ["a", "b"])
    }

    func testBarePipeCannotSeedAHeaderlessTable() {
        let text = "|---|---|\n|\nPath is foo | bar"
        XCTAssertFalse(MarkdownParser().parse(text).blocks.contains { $0.kind == .tableSeparatorRow })
        XCTAssertNil(MarkdownTableModel.parseTableBlock(text: text, cursorLocation: 0, allowHeaderless: true))
    }
}

/// A caret landing among a frozen table's concealed rows (click right of
/// the grid, context-menu seeding, vertical arrows) snaps out instead of
/// resting where typing would edit the hidden pipe source invisibly.
final class MarkdownFrozenTableCaretTests: XCTestCase {
    @MainActor
    func testNormalizerEjectsACaretSeededInsideConcealedRows() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "before\n\n| H | I |\n|---|---|\n| a | b |\n\nafter\n"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let separator = (source as NSString).range(of: "|---|").location + 1
        container.textView.setSelectedRange(NSRange(location: separator, length: 0))
        let moved = container.textView.normalizeFrozenTableCaretIfNeeded()

        if moved {
            let tableEnd = (source as NSString).range(of: "| a | b |").location + 9
            XCTAssertGreaterThanOrEqual(container.textView.selectedRange().location, tableEnd)
        } else {
            // Headless renders may not freeze the grid (no real layout pass);
            // the normalizer must then leave the selection alone.
            XCTAssertEqual(container.textView.selectedRange().location, separator)
        }
    }
}

/// A find match inside a frozen table presents the table as source so the
/// matched selection is visible; an ordinary drag-through selection
/// (extending beyond the table) keeps the frozen grid with its tint.
final class MarkdownTableFindMatchPresentationTests: XCTestCase {
    private func plan(for source: String, activeRange: NSRange) -> MarkdownAttributeRenderer.TableGridPlan {
        let renderer = MarkdownAttributeRenderer()
        let parsed = MarkdownParser().parse(source)
        let policy = MarkupVisibilityPolicy(activeRanges: [activeRange])
        return renderer.tableGridPlan(
            blocks: parsed.blocks, source: source, visibilityPolicy: policy, restrictedTo: nil, width: 600
        )
    }

    func testInteriorSelectionPresentsSource() {
        let source = "| H | I |\n|---|---|\n| alpha | b |\n\nafter\n"
        let match = (source as NSString).range(of: "alpha")
        let plan = self.plan(for: source, activeRange: match)
        XCTAssertTrue(plan.attachmentByHeaderLocation.isEmpty, "no grid attachment while the match selection is inside")
    }

    func testDragThroughSelectionKeepsTheGrid() {
        let source = "| H | I |\n|---|---|\n| alpha | b |\n\nafter\n"
        let through = NSRange(location: 0, length: (source as NSString).range(of: "after").location + 2)
        let plan = self.plan(for: source, activeRange: through)
        XCTAssertFalse(plan.attachmentByHeaderLocation.isEmpty, "drag-through keeps the frozen grid")
    }

    func testMatchAtEitherTableBoundaryPresentsSource() {
        let table = "| A | B |\n|---|---|\n| One | Two |"
        let source = table + "\n\nAfter"
        for location in [0, table.utf16.count - 1] {
            let match = NSRange(location: location, length: 1)
            XCTAssertTrue(plan(for: source, activeRange: match).renderedRanges.isEmpty)
        }
    }
}

