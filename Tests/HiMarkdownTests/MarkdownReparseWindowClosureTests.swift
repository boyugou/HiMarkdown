import MarkdownCore
import XCTest

/// A reparse window must be closed under every rule that widens it: growing it
/// to cover a paragraph run or an indented line's neighbors can land its edge
/// inside a multi-line block (a comment, a fence), and the slice parse then
/// classifies that block's tail on its own.
final class MarkdownReparseWindowClosureTests: XCTestCase {
    func testDashesTypedInCodeCanCloseFrontMatter() {
        assertEditMatchesFullParse(in: "---\na: b\n```\ncode\n```\ntext\n", at: 13, inserting: "---\n")
    }

    /// The parser reads a line separator as text, so the line goes on after it.
    func testACommentCanEndBehindALineSeparatorInCode() {
        for separator in ["\u{2028}", "\u{2029}", "\u{85}", "\u{0B}", "\u{0C}"] {
            let start = "<!-- a\n```\na\(separator)b c\n```\ntext\n"
            let place = (start as NSString).range(of: "b c")
            assertEditMatchesFullParse(in: start, at: NSMaxRange(place), inserting: "-->")
        }
    }

    func testALineThatBecomesTextJoinsTheUnderlinedHeadingBelow() {
        assertEditMatchesFullParse(in: ": a\nb\n===\n\ntext\n", at: 0, deleting: 2, inserting: "")
        assertEditMatchesFullParse(in: ": a\nb\n===\n\ntext\n", at: 0, deleting: 2, inserting: "#")
    }

    func testABackslashDependsOnTheLineBelow() {
        assertEditMatchesFullParse(in: "- a\\\nb\n- c\n", at: 4, inserting: "\n")
        assertEditMatchesFullParse(in: "a\\\n\nb\n- c\n", at: 3, deleting: 1, inserting: "")
    }

    func testAnIndentedLineOfAQuoteDependsOnTheLinesAbove() {
        assertEditMatchesFullParse(in: "> a\n>\n>     *b*\n>     *c*\n", at: 5, inserting: " d")
        assertEditMatchesFullParse(in: "> a\n> d\n>     *b*\n>     *c*\n", at: 6, deleting: 1, inserting: "")
    }

    private func assertEditMatchesFullParse(
        in start: String, at location: Int, deleting length: Int = 0, inserting text: String, line: UInt = #line
    ) {
        // A short document is always parsed as a whole.
        let source = start + "\n" + String(repeating: "More text.\n\n", count: 100)
        let parser = MarkdownParser()
        var statistics = ParseStatistics()
        let before = parser.resolveParse(
            source: source, prior: nil, pendingRange: nil, spliceAllowed: false, statistics: &statistics
        ).state
        let edited = NSRange(location: location, length: length)
        let result = (source as NSString).replacingCharacters(in: edited, with: text)
        let tracker = MarkdownEditTracker()
        tracker.remap(
            forEditedRange: NSRange(location: location, length: text.utf16.count), delta: text.utf16.count - length
        )
        tracker.recordEdit(
            affectedRange: edited, source: result,
            parsed: .init(
                sourceOrderedBlocks: before.sourceOrderedBlocks, sourceLength: source.utf16.count,
                multiLineSpanRanges: []
            ),
            sourceCodeMode: false, reachesOtherLines: false
        )
        let after = parser.resolveParse(
            source: result, prior: before.asPrior, pendingRange: tracker.pendingRange,
            spliceAllowed: !tracker.forcesFullReparse, statistics: &statistics
        ).state.document
        let full = parser.parse(result)
        XCTAssertEqual(
            MarkdownReparseWindowPlanner.sourceOrderedBlocks(after.blocks),
            MarkdownReparseWindowPlanner.sourceOrderedBlocks(full.blocks), line: line
        )
        XCTAssertEqual(
            MarkdownReparseWindowPlanner.sourceOrderedSpans(after.spans),
            MarkdownReparseWindowPlanner.sourceOrderedSpans(full.spans), line: line
        )
    }

    private let parser = MarkdownParser()
    private let planner = MarkdownReparseWindowPlanner()

    private func signature(_ blocks: [MarkdownBlock]) -> String {
        MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks)
            .map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }
            .joined(separator: "|")
    }

    private func deletionWindow(
        in source: String,
        at location: Int
    ) -> (newSource: String, window: NSRange, prior: ParsedMarkdown) {
        let ns = source as NSString
        let prior = parser.parse(source)
        let deleted = NSRange(location: location, length: 1)
        let newSource = ns.replacingCharacters(in: deleted, with: "")
        let planned = planner.reparseRange(
            source: newSource, parsedBlocks: prior.blocks,
            editRange: deleted, editDelta: -1,
            parsedBlocksAreSourceOrdered: false
        )
        return (newSource, (newSource as NSString).paragraphRange(for: planned), prior)
    }

    private func assertWindowDoesNotCutABlock(
        _ window: NSRange, prior: ParsedMarkdown, editLocation: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for block in prior.blocks where block.kind == .htmlComment {
            // Blocks after the edit trail the new source by one deleted character.
            let range = block.sourceRange.location >= editLocation + 1
                ? NSRange(location: block.sourceRange.location - 1, length: block.sourceRange.length)
                : block.sourceRange
            let startCuts = range.location < window.location && window.location < NSMaxRange(range)
            let endCuts = range.location < NSMaxRange(window) && NSMaxRange(window) < NSMaxRange(range)
            XCTAssertFalse(
                startCuts || endCuts,
                "window \(window) cuts the comment at \(range)",
                file: file,
                line: line
            )
        }
    }

    func testIndentedLineBelowACommentDoesNotPullTheWindowIntoTheComment() {
        let source = "<!-- open ->\nmiddle\nclose -->\n\tTabbed\n**bold** words\nbelow\n        indented tail\nafter\n"
        let location = (source as NSString).range(of: "indented tail").location + 2
        let (newSource, window, prior) = deletionWindow(in: source, at: location)

        assertWindowDoesNotCutABlock(window, prior: prior, editLocation: location)
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }

    func testFuzzFoundCommentAndTabbedLineChainMatchesFullParse() {
        let source = "<!-- c ->\n==\nx=1\n<!-- c -->\n\tTabbed\n=plain **b** `c`\nx=1\n        deeper indented\n"
            + "[rd]: https://x.=e=xa-mple\n   thee spaces\n[^1]-: n-ote\n| 1 | 2 |\n=- [ ] task\n<!-- c -->\n> [!NOTE]\n"
        let location = 75
        XCTAssertEqual((source as NSString).substring(with: NSRange(location: location, length: 1)), "e")
        let (newSource, window, prior) = deletionWindow(in: source, at: location)

        assertWindowDoesNotCutABlock(window, prior: prior, editLocation: location)
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }
}

/// A setext heading that dissolves frees its underline line to become paragraph
/// text for the underline-shaped line below it, so the cascade reaches a line the
/// edit's window never contained.
extension MarkdownReparseWindowClosureTests {
    private func insertionWindow(
        in source: String,
        insert: String,
        at location: Int
    ) -> (newSource: String, window: NSRange, prior: ParsedMarkdown) {
        let ns = source as NSString
        let prior = parser.parse(source)
        let edit = NSRange(location: location, length: 0)
        let newSource = ns.replacingCharacters(in: edit, with: insert)
        let planned = planner.reparseRange(
            source: newSource, parsedBlocks: prior.blocks,
            editRange: edit, editDelta: (insert as NSString).length,
            parsedBlocksAreSourceOrdered: false
        )
        return (newSource, (newSource as NSString).paragraphRange(for: planned), prior)
    }

    func testDissolvingASetextHeadingRepairsTheUnderlineBelowTheWindow() {
        let source = "   words\n===\n===\n\n" + String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let (newSource, window, prior) = insertionWindow(in: source, insert: "-", at: 2)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }

    func testFuzzFoundDissolvingHeadingChainMatchesFullParse() {
        let source = "   -thre=e -spaces\n===\n===\n\ncode\n   -three space=s==> ot=e\n"
        let (newSource, window, prior) = insertionWindow(in: source, insert: "-", at: 2)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }
}

/// An unterminated fence absorbs every line to the end of the document, empty
/// ones included. A slice that ends inside that run closes the fence at the
/// slice edge, so the splice must fall back to a full parse.
extension MarkdownReparseWindowClosureTests {
    func testUnterminatedFenceEndingInEmptyLinesIsNotCutAtTheWindowEdge() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let source = filler + "- [ ] task\n        deeper indented\nplain **b** `c`\n```\n\n\n"
        let location = (source as NSString).range(of: "indented", options: .backwards).location + 6
        let (newSource, window, prior) = insertionWindow(in: source, insert: "=", at: location)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }

    func testFuzzFoundUnterminatedFenceAtEndMatchesFullParse() {
        let source = "| A | B |\n1. one\nx=1\n- [ ] task\ntitle: t\n    indented\n===\n# Head\n| 1 | 2 |\n\tTabbed\n"
            + "        deeper indented\nplain **b** `c`\n\n- [ ] task\n        deeper indented\nplain **b** `c`\n```\n\n\n"
        let location = (source as NSString).range(of: "indented", options: .backwards).location + 6
        XCTAssertEqual(location, 156)
        let (newSource, window, prior) = insertionWindow(in: source, insert: "=", at: location)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }
}

/// An indented line directly under a table is pulled into the table's window
/// (its kind is decided by the row above it), which can strand it from a `:`
/// description line below that pairs with it as a definition term.
extension MarkdownReparseWindowClosureTests {
    func testIndentedTermBelowATableKeepsItsDescriptionPartner() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let source = "|---|---|\n| A | B |\n    indented\n: definition\n\n" + filler
        let (newSource, window, prior) = deletionWindow(in: source, at: 3)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }
}

/// A raw HTML block runs from its opener to the next blank line, so an edit that forms the
/// opener, or removes the blank line that ended the block, changes lines below the edit.
extension MarkdownReparseWindowClosureTests {
    func testFormingAnHTMLBlockOpenerTakesTheLinesBelowIt() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let source = "Intro line\n<-div>-\nfollowing line\nanother line\n\n" + filler
        let location = (source as NSString).range(of: "<-div>").location + 1
        let (newSource, window, prior) = deletionWindow(in: source, at: location)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }

    func testRemovingTheBlankLineAfterAnHTMLBlockExtendsItOverTheNextLines() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let source = "<div>\nhtml line\n\nfollowing line\nanother line\n\n" + filler
        let location = (source as NSString).range(of: "html line\n").upperBound
        let (newSource, window, prior) = deletionWindow(in: source, at: location)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }

    func testFuzzFoundFormedHTMLBlockMatchesFullParse() {
        let source = "===\nterm\n-   t-h===r-ee= spa=es\n1 -one\nterm\n--\n1=. oe\n<-div>-\ni=tle: t\n\n"
        let (newSource, window, prior) = deletionWindow(in: source, at: 55)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks))
    }
}

/// Return in the middle of a line splits it into two lines: both halves change, so the window
/// must cover both, or the second half loses its block.
extension MarkdownReparseWindowClosureTests {
    func testSplittingALineWithReturnKeepsBothHalves() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 20)
        let source = filler + "A second line of ordinary prose, long enough that edits land in the middle of it.\n\nnext paragraph\n"
        let location = (source as NSString).range(of: "A second line").location + 56
        let (newSource, window, prior) = insertionWindow(in: source, insert: "\n", at: location)

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: window)
        XCTAssertEqual(signature(incremental.blocks), signature(parser.parse(newSource).blocks), "window \(window)")
    }
}
