import MarkdownCore
import XCTest
@testable import MarkdownRender

/// The parser, the parser after an edit, and the table model must agree on where a table ends.
final class MarkdownTableBoundaryTests: XCTestCase {
    private let parser = MarkdownParser()

    private func kinds(_ source: String) -> [MarkdownBlock.Kind] {
        MarkdownReparseWindowPlanner.sourceOrderedBlocks(parser.parse(source).blocks).map(\.kind)
    }

    func testARuleUnderATableDoesNotTurnItsLastRowIntoAHeading() {
        XCTAssertEqual(
            kinds("a | b\n---|---\n1 | 2\n---"),
            [.tableHeaderRow, .tableSeparatorRow, .tableDataRow, .thematicBreak]
        )
        XCTAssertEqual(kinds("a | b\n---"), [.heading(level: 2)])
    }

    func testARowCanStartWithAColon() {
        XCTAssertEqual(
            kinds("a | b\n---|---\n: 1 | 2\n3 | 4\n: 5 | 6"),
            [.tableHeaderRow, .tableSeparatorRow, .tableDataRow, .tableDataRow, .tableDataRow]
        )
        XCTAssertEqual(kinds("Term\n: 1 | 2"), [.definitionTerm, .definitionDescription])
    }

    func testTheLastRowIsNotATerm() {
        XCTAssertEqual(
            kinds("a | b\n---|---\n1 | 2\n: text"),
            [.tableHeaderRow, .tableSeparatorRow, .tableDataRow, .paragraph]
        )
    }

    func testRandomTablesHaveOneBoundary() {
        let lines = [
            "a | b", "a | b", "---|---", "---|---", "1 | 2", ": 1 | 2", ": a | b | c", "| |", ": text", "Term", "text",
            "", "---", "===", "# Heading", "- item", "- a | b", "> a | b", "    a | b", "```", "<!-- a | b -->",
            "[^1]: a | b", "$$"
        ]
        let filler = String(repeating: "Filler text.\n\n", count: 12)
        var state: UInt64 = 88_172_645_463_325_252
        func next(_ count: Int) -> Int {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Int(state % UInt64(count))
        }
        var partialWindows = 0
        for _ in 0..<Self.documentCount {
            let document = (0..<(3 + next(7))).map { _ in lines[next(lines.count)] }
            let before = filler + document.joined(separator: "\n") + "\n\n" + filler
            let index = next(document.count)
            let start = filler.utf16.count + document[..<index].reduce(0) { $0 + $1.utf16.count + 1 }
            let line = NSRange(location: start, length: document[index].utf16.count)
            let (edit, text): (NSRange, String) = switch next(4) {
            case 0: (line, lines[next(lines.count)])
            case 1: (NSRange(location: start, length: 0), [": ", "x", "\n", "|", "-"][next(5)])
            case 2: (NSRange(location: start, length: min(1, line.length)), "")
            default: (NSRange(location: NSMaxRange(line), length: 0), ["\n", " |", "-", "\n: "][next(4)])
            }
            let after = (before as NSString).replacingCharacters(in: edit, with: text)
            let prior = parser.parse(before)
            let window = MarkdownReparseWindowPlanner().reparseRange(
                source: after, parsedBlocks: prior.blocks, editRange: edit, editDelta: text.utf16.count - edit.length
            )
            if window.length < after.utf16.count / 2 { partialWindows += 1 }
            let edited = MarkdownReparseWindowPlanner.sourceOrderedBlocks(
                parser.parseIncremental(source: after, prior: prior, safeRange: window).blocks
            )
            let full = MarkdownReparseWindowPlanner.sourceOrderedBlocks(parser.parse(after).blocks)
            XCTAssertEqual(edited, full, "\(document) with \(text.debugDescription) at \(edit)")

            for run in MarkdownAttributeRenderer().tableRuns(in: full) {
                let model = MarkdownTableModel.parseTableBlock(
                    text: after, cursorLocation: run.carrier.sourceRange.location,
                    allowHeaderless: run.allowHeaderless
                )
                XCTAssertEqual(
                    model.map { NSMaxRange($0.blockRange) }, run.rows.last.map { NSMaxRange($0.sourceRange) },
                    "\(document) with \(text.debugDescription) at \(edit)"
                )
            }
        }
        XCTAssertGreaterThan(partialWindows, Self.documentCount / 20)
    }

    private static let documentCount = ProcessInfo.processInfo.environment["HIMARKDOWN_TABLE_DOCUMENTS"]
        .flatMap(Int.init) ?? 1500
}
