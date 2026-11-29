import XCTest
@testable import MarkdownCore

/// Pins `MarkdownTableLineClassifier` against the parser's actual table
/// formation. The fixtures are placed UNDER a header/separator, so this tests
/// CONTINUATION: any line `isTableContinuationLine` accepts must extend the
/// table as a data row, and any line it rejects must terminate it. The editing
/// model's extent scan (`MarkdownTableModel.parseTableBlock`) uses the same
/// continuation predicate, so this also pins model and parser in lockstep — a
/// divergence is the source-corruption class the classifier exists to prevent
/// (the model absorbing adjacent prose, or excluding rows the parser kept).
/// A content-free pipe row (`| |`, `|||`) continues a table but must NOT start
/// one; `testContentFreeRowsContinueButDoNotStartATable` pins that asymmetry.
final class MarkdownTableLineParityTests: XCTestCase {
    private let parser = MarkdownParser()

    private func parserAcceptsAsDataRow(_ line: String) -> Bool {
        let source = "| H | I |\n|---|---|\n\(line)\n"
        let blocks = parser.parse(source).blocks
        let lineStart = ("| H | I |\n|---|---|\n" as NSString).length
        return blocks.contains {
            $0.kind.isTableDataRowKind && $0.sourceRange.location == lineStart
        }
    }

    func testClassifierMatchesParserAcrossTheFixtureSweep() {
        let fixtures = [
            "| a | b |",
            "a | b",
            "| a \\| b |",
            "price is 5 \\| 6",
            "| |",
            "|||",
            "# Results | 2024",
            "> a | b",
            "- a | b",
            "3. a | b",
            "plain prose",
            "  | indented | row |",
            "|---|---|",
            "    | four-space | row |",
        ]
        for line in fixtures {
            let parserSaysRow = parserAcceptsAsDataRow(line)
            // Continuation predicate: the fixtures sit UNDER a header/separator,
            // so an all-empty `| |` / `|||` row is a valid empty-cell data row.
            let classifierSaysRow = MarkdownTableLineClassifier.isTableContinuationLine(line)
            // The classifier may be a SUPERSET on separator-shaped lines
            // (it classifies them as table lines; the parser types them as
            // separators, not data rows) — both belong to the table.
            if line == "|---|---|" { continue }
            XCTAssertEqual(
                classifierSaysRow, parserSaysRow,
                "divergence on \(line.debugDescription): classifier=\(classifierSaysRow) parser=\(parserSaysRow)"
            )
        }
    }

    func testContentFreeRowsContinueButDoNotStartATable() {
        // The leniency is asymmetric: a content-free pipe row continues an open
        // table but must never START one (else a stray `| |` or `||` line, or a
        // blank-ish pipe line, would seed a spurious table and absorb neighbors).
        for line in ["| |", "|||", "|  |  |"] {
            XCTAssertTrue(MarkdownTableLineClassifier.isTableContinuationLine(line), "\(line) continues")
            XCTAssertFalse(MarkdownTableLineClassifier.isTableLine(line), "\(line) must not start a table")
            // As a header above a separator, no table forms.
            let blocks = parser.parse("\(line)\n| --- | --- |\n| a | b |\n").blocks
            XCTAssertFalse(
                blocks.contains { $0.kind == .tableHeaderRow },
                "\(line.debugDescription) as a header wrongly formed a table"
            )
        }
    }
}

private extension MarkdownBlock.Kind {
    var isTableDataRowKind: Bool {
        switch self {
        case .tableHeaderRow, .tableSeparatorRow, .tableDataRow: return true
        default: return false
        }
    }
}
