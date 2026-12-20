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
