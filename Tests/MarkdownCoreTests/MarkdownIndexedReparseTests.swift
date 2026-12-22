import XCTest
@testable import MarkdownCore

final class MarkdownIndexedReparseTests: XCTestCase {
    private let source = String(repeating: "Earlier paragraph.\n\n", count: 30) + """
    Paragraph **bold** and `code`.
    soft line

    ```swift
    let value = 1
    more code
    ```

    $$
    x = 1
    $$

    <!-- a comment
    continuing here -->

    | A | B |
    | --- | --- |
    | one | two |

    Tail paragraph.
    """

    func testIndexedTouchedBlocksMatchLinearScanIncludingAdjacency() {
        let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(MarkdownParser().parse(source).blocks)
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
        let planner = MarkdownReparseWindowPlanner()
        for location in 0...source.utf16.count {
            for length in [0, 1, 2, 20] {
                let window = NSRange(location: location, length: length)
                XCTAssertEqual(
                    planner.touchedBlocks(intersecting: window, in: blocks, blockIndex: index),
                    planner.touchedBlocks(intersecting: window, in: blocks),
                    "window \(window)"
                )
            }
        }
    }

    func testIndexedPlansMatchLinearPlansAcrossEditsAndLengthChanges() {
        let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(MarkdownParser().parse(source).blocks)
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
        let ns = source as NSString
        let planner = MarkdownReparseWindowPlanner()
        for location in stride(from: 0, through: ns.length, by: 3) {
            for insertion in ["x", "\n", "`", "\u{1F600}", ""] {
                let edit = NSRange(location: location, length: insertion.isEmpty ? min(3, ns.length - location) : 0)
                let changed = ns.replacingCharacters(in: edit, with: insertion)
                let delta = insertion.utf16.count - edit.length
                let linear = planner.reparseRange(
                    source: changed,
                    parsedBlocks: blocks,
                    editRange: edit,
                    editDelta: delta,
                    parsedBlocksAreSourceOrdered: true
                )
                let indexed = planner.reparseRange(
                    source: changed,
                    parsedBlocks: blocks,
                    editRange: edit,
                    editDelta: delta,
                    parsedBlocksAreSourceOrdered: true,
                    sourceOrderedBlockIndex: index
                )
                XCTAssertEqual(indexed, linear, "edit \(edit) with \(insertion.debugDescription)")
            }
        }
    }

    /// One edited line decides whether other lines of the same quote are code.
    func testEditingAFenceInAQuoteReparsesTheWholeQuote() {
        let filler = String(repeating: "Earlier paragraph.\n\n", count: 30)
        let edits: [(quote: String, find: String, replace: String)] = [
            ("> ~~~\n> a #tag\n> b\n> c\n> ~~", "> ~~\n", "> ~~~\n"),
            ("> ~~~\n> a #tag\n> b\n> c\n> ~~~", "c\n> ~~~", "c\n> ~~"),
            ("> ~~\n> a #tag\n> b\n> ~~~", "> ~~\n", "> ~~~\n"),
            ("> ```\n> a\n> b #tag\n> c\n> ```", "> ```\n> a", "> ``\n> a"),
            ("> ~~\n> [!NOTE]\n> a #tag\n> ~~~", "> ~~\n", "> ~~~\n"),
            ("> ~~~\n> [!NOTE]\n> a #tag\n> ~~~", "> ~~~\n> [", "> ~~\n> ["),
            ("> ~~~\n> [!NOTE]\n> a #tag\n> ~~", "> ~~\n", "> ~~~\n"),
            ("> [!NOTE]\n> ~~~\n> a #tag\n> ~~", "> ~~\n", "> ~~~\n")
        ]
        let parser = MarkdownParser()
        for (quote, find, replace) in edits {
            let before = filler + quote + "\n\n" + filler
            let prior = parser.parse(before)
            let line = (before as NSString).range(of: find)
            let after = (before as NSString).replacingCharacters(in: line, with: replace)
            let window = MarkdownReparseWindowPlanner().reparseRange(
                source: after, parsedBlocks: prior.blocks, editRange: line,
                editDelta: replace.utf16.count - line.length
            )
            let spliced = parser.parseIncremental(source: after, prior: prior, safeRange: window)
            let full = parser.parse(after)
            XCTAssertEqual(
                MarkdownReparseWindowPlanner.sourceOrderedBlocks(spliced.blocks),
                MarkdownReparseWindowPlanner.sourceOrderedBlocks(full.blocks), quote
            )
            XCTAssertEqual(spliced.spans, full.spans, quote)
        }
    }

    func testSourceCodeModeDoesNotUseTheMarkdownBlockIndex() {
        let source = "| Name |\n| --- |\n| Old |\nAfter\n"
        let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(MarkdownParser().parse(source).blocks)
        let tracker = MarkdownEditTracker()
        tracker.recordEdit(
            affectedRange: NSRange(location: 20, length: 1), source: source,
            parsed: .init(
                sourceOrderedBlocks: blocks, sourceLength: source.utf16.count, multiLineSpanRanges: [],
                sourceOrderedBlockIndex: MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
            ), sourceCodeMode: true
        )
        XCTAssertEqual(tracker.pendingRange, NSRange(location: 17, length: 8))
    }
}
