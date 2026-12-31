import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownTablePasteTests: XCTestCase {
    func testTablePasteCannotSplitASourceCharacterOrLineBreak() {
        let source: NSString = "笔记 👩🏽‍💻\r\nMore"
        let table = "| A | B |\n|---|---|\n| 1 | 2 |"
        for token in ["👩🏽‍💻", "\r\n"] {
            let range = source.range(of: token)
            let middle = NSRange(location: range.location + 1, length: 0)
            XCTAssertNil(MarkdownTablePaste.insertionEdit(table: table, in: source, selection: middle))
            XCTAssertNotNil(MarkdownTablePaste.insertionEdit(table: table, in: source, selection: range))
        }
    }

    func testTabSeparatedRowsBecomeMarkdownTable() {
        let tsv = "Name\tScore\nAlpha\t10\nBeta\t200"
        let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv)
        XCTAssertEqual(table, """
        | Name | Score |
        | --- | --- |
        | Alpha | 10 |
        | Beta | 200 |
        """)
    }

    func testQuotedFieldsKeepNewlinesTabsQuotesPipesAndEmptyColumns() throws {
        let raw = "Name\tNotes\tExtra\r\n中文\t\"first\r\nsecond \"\"quoted\"\"\tend | x\"\t\r\n👩🏽‍💻\tOK\tlast"
        let table = try XCTUnwrap(MarkdownTablePaste.tableMarkdown(fromPasteboardText: raw))
        XCTAssertEqual(
            table,
            "| Name | Notes | Extra |\n| --- | --- | --- |\n| 中文 | first<br>second \"quoted\"\tend \\| x |  |\n| 👩🏽‍💻 | OK | last |"
        )
        let plain = MarkdownClipboardCommands.plainText(from: table)
        XCTAssertEqual(plain, raw.replacingOccurrences(of: "\r\n", with: "\n"))
        XCTAssertEqual(MarkdownTablePaste.tableMarkdown(fromPasteboardText: plain), table)
    }

    func testTabIndentedCodeAndProseWithAnIsolatedTabStayLiteral() {
        for text in ["func f() {\n\twork()\n}", "\talpha()\n\tbeta()", "A note\n\nKey\tValue\nEnd.",
                     "Name\tNote\nA\t\"unfinished", "A\tB\nC\t\"literal\"junk"] {
            XCTAssertNil(MarkdownTablePaste.tableMarkdown(fromPasteboardText: text), text)
        }
    }

    func testSpreadsheetValuesThatLookLikeMarkdownStillCopyAsLiteralData() throws {
        let tsv = "Key\tValue\n1\t**literal** :rocket:\n2\t<br>\n3\ta\\|b\n4\t\"first\\\nsecond\"\n5\t[guide](path)"
        let table = try XCTUnwrap(MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv))
        XCTAssertEqual(MarkdownClipboardCommands.plainText(from: table), tsv)
    }

    func testCopyingJustOneMultilineCellReturnsItsTextWithoutTSVQuoting() {
        let source = "Name|Notes\n---|---\n一|first<br>second"
        let cell = (source as NSString).range(of: "first<br>second")
        XCTAssertEqual(MarkdownClipboardCommands.plainText(from: source, ranges: [cell]), "first\nsecond")
    }

    func testUnicodeLineSeparatorsInSpreadsheetValuesStayInsideTheirCell() {
        let tsv = "Key\tNotes\nx\t\"甲\u{2028}乙\u{2029}丙\""
        XCTAssertEqual(
            MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv),
            "| Key | Notes |\n| --- | --- |\n| x | 甲<br>乙<br>丙 |"
        )
    }

    func testMixedPhysicalTerminatorsAndEscapedQuotesAtTheEndOfAField() {
        let text = "a\tb\rc\t\"a\"\"b\"\"\"\r\nd\te\n"
        XCTAssertEqual(
            MarkdownTablePaste.tableMarkdown(fromPasteboardText: text),
            "| a | b |\n| --- | --- |\n| c | a\"b\" |\n| d | e |"
        )
    }

    func testNonTabularPasteRecognitionBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let text = String(repeating: "Ordinary text, 中文 and 👩🏽‍💻.\n", count: 12_000)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric()], options: options) {
            XCTAssertNil(MarkdownTablePaste.tableMarkdown(fromPasteboardText: text))
        }
    }

    func testTrailingNewlineIgnored() {
        let tsv = "A\tB\n1\t2\n"
        let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv)
        XCTAssertEqual(table?.components(separatedBy: "\n").count, 3) // header + sep + 1 row
    }

    func testShortRowsPaddedToColumnCount() {
        let tsv = "A\tB\tC\n1\t2"
        let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv)
        XCTAssertEqual(table, """
        | A | B | C |
        | --- | --- | --- |
        | 1 | 2 |  |
        """)
    }

    func testPipeInCellIsEscaped() {
        let tsv = "a|b\tc\nx\ty"
        let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv)
        XCTAssertTrue(table?.contains("a\\|b") == true)
    }

    func testPasteEscapesBackslashBeforePipeSoCellRoundTrips() {
        // A TSV cell whose literal text is `a\|b` (backslash then pipe) must stay
        // ONE cell. Escaping only the pipe stored `a\\|b`, which re-parses as the
        // escaped backslash `a\` plus an unescaped pipe -> two cells (data loss).
        let tsv = "h1\th2\na\\|b\tx"
        let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: tsv)!
        let bodyRow = String(table.split(separator: "\n").last!)
        let cells = MarkdownTableModel.splitCells(bodyRow)
        XCTAssertEqual(cells.count, 2, "the escaped pipe must not split the cell: \(bodyRow)")
        XCTAssertEqual(
            MarkdownTableModel.displayText(forSourceCell: cells[0].trimmingCharacters(in: .whitespaces)),
            "a\\|b",
            "the cell round-trips to its literal backslash-pipe text"
        )
    }

    func testPlainProseWithCommasIsNotATable() {
        XCTAssertNil(
            MarkdownTablePaste
                .tableMarkdown(fromPasteboardText: "Hello, world, this is prose\nSecond line, also prose")
        )
    }

    func testSingleLineIsNotATable() {
        XCTAssertNil(MarkdownTablePaste.tableMarkdown(fromPasteboardText: "Name\tScore"))
    }

    func testNoTabIsNotATable() {
        XCTAssertNil(MarkdownTablePaste.tableMarkdown(fromPasteboardText: "line one\nline two"))
    }

    func testSanitizeForSingleCellKeepsLineAndTabBoundaries() {
        XCTAssertEqual(MarkdownTablePaste.sanitizeForSingleCell("a\tb\nc\td"), "a\tb\nc\td")
    }

    func testSanitizeForSingleCellLeavesPipesLiteralForTheDisplayField() {
        // The sanitized text goes into the cell editor (display text); committing
        // the cell escapes pipes for the source. Escaping here too would
        // double-escape, so a literal pipe is left as-is.
        XCTAssertEqual(MarkdownTablePaste.sanitizeForSingleCell("x | y"), "x | y")
    }

    func testPasteWithPipeIntoCellRoundTripsWithoutDoubleEscaping() {
        // Paste "a|b" into a cell, then commit: stored as one escape (`a\|b`),
        // which displays back as "a|b" — not double-escaped to `a\\\|b`.
        let display = MarkdownTablePaste.sanitizeForSingleCell("a|b")
        XCTAssertEqual(display, "a|b")
        let table = "| H |\n| --- |\n| old |"
        let row = (table as NSString).range(of: "| old |").location
        let edit = MarkdownTableEditor.setCellTextEdit(
            text: table, selectedRange: NSRange(location: row, length: 0), row: 2, column: 0, newText: display
        )!
        let newSource = (table as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        let stored = MarkdownTableEditor.parseTableBlock(text: newSource, cursorLocation: row)!
            .cells[2][0].trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(stored, "a\\|b", "stored with exactly one escape")
        XCTAssertEqual(MarkdownTableEditor.displayText(forSourceCell: stored), "a|b", "round-trips to the literal pipe")
    }

    func testSanitizeForSingleCellPreservesSpacing() {
        XCTAssertEqual(MarkdownTablePaste.sanitizeForSingleCell("  one   two \n three "), "  one   two \n three ")
    }

    func testSanitizeForSingleCellNormalizesCRLF() {
        XCTAssertEqual(MarkdownTablePaste.sanitizeForSingleCell("one\r\ntwo"), "one\ntwo")
    }
}
