import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Verifies that `MarkdownParser.parseIncremental` produces a parse equivalent
/// to a full re-parse for typical edits — the load-bearing invariant for the
/// per-keystroke fast path.
final class MarkdownParserIncrementalTests: XCTestCase {
    private let parser = MarkdownParser()

    /// Compares two parses for full structural equivalence. Every field a parse
    /// carries — kind, source range, markup/content/trailing ranges, and (for
    /// blocks) column alignments — must match a full re-parse of the same source,
    /// since an incremental splice claims to be indistinguishable from one.
    /// `MarkdownBlock`/`MarkdownSpan` are `Equatable`, so the whole values are
    /// compared after sorting by source range (incremental splicing may emit a
    /// different block ordering, which is not itself a defect).
    private func assertEquivalent(
        _ incremental: ParsedMarkdown,
        _ full: ParsedMarkdown,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(incremental.source, full.source, file: file, line: line)
        XCTAssertEqual(
            Self.sortedBySourceRange(incremental.blocks),
            Self.sortedBySourceRange(full.blocks),
            "blocks differ",
            file: file,
            line: line
        )
        XCTAssertEqual(
            Self.sortedBySourceRange(incremental.spans),
            Self.sortedBySourceRange(full.spans),
            "spans differ",
            file: file,
            line: line
        )
    }

    private static func sortedBySourceRange(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        blocks.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
            $1.sourceRange.location,
            $1.sourceRange.length
        ) }
    }

    private static func sortedBySourceRange(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        spans.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
            $1.sourceRange.location,
            $1.sourceRange.length
        ) }
    }

    func testIncrementalEqualsFullForCharInsertionInsideParagraph() {
        let priorSource = "# Title\n\nFirst paragraph.\n\nSecond paragraph.\n\nThird paragraph.\n"
        let nsPrior = priorSource as NSString
        let prior = parser.parse(priorSource)

        // Insert a char inside the second paragraph.
        let insertionLocation = nsPrior.range(of: "Second").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "x"
        )
        let nsNew = newSource as NSString

        // The safe range covers the affected paragraph; computed by the planner.
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: 1)
        )

        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        let full = parser.parse(newSource)
        XCTAssertEqual(nsNew.length, incremental.source.count)
        assertEquivalent(incremental, full)
    }

    func testIncrementalEqualsFullForDeletionInsideParagraph() {
        let priorSource = "Alpha bravo charlie\n\nDelta echo foxtrot.\n"
        let prior = parser.parse(priorSource)
        let nsPrior = priorSource as NSString
        let deletionRange = nsPrior.range(of: "bravo ")
        let newSource = (priorSource as NSString).replacingCharacters(in: deletionRange, with: "")
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: deletionRange.location, length: 0)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalKeepsReferenceLinkWhenEditingUsageParagraph() {
        // The definition lives outside the reparse slice; resolving the usage
        // requires the document-wide definition map, not just the slice's.
        let priorSource = "See the [docs][ref] here today.\n\nMiddle padding paragraph.\n\n[ref]: https://example.com\n"
        let prior = parser.parse(priorSource)
        let insertionLocation = (priorSource as NSString).range(of: "today").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "x"
        )
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: 0),
            editDelta: 1
        )
        XCTAssertLessThan(safeRange.length, (newSource as NSString).length, "edit should stay windowed")
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalResolvesNewlyTypedReferenceUsage() {
        let priorSource = "See the docs here today okay.\n\nMiddle padding paragraph.\n\n[ref]: https://example.com\n"
        let prior = parser.parse(priorSource)
        let replaced = (priorSource as NSString).range(of: "docs")
        let newSource = (priorSource as NSString).replacingCharacters(in: replaced, with: "[docs][ref]")
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: replaced,
            editDelta: 7
        )
        XCTAssertLessThan(safeRange.length, (newSource as NSString).length, "edit should stay windowed")
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalEqualsFullForEditNearHeadingBoundary() {
        let priorSource = "## A heading\n\nFollow-up paragraph here.\n"
        let prior = parser.parse(priorSource)
        let insertionLocation = (priorSource as NSString).range(of: "Follow-up").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "z"
        )
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: 1)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalEqualsFullForEditInsideDefinitionDescription() {
        // Editing a definition description in isolation would, without the
        // planner widening the window to the owning term, leave the description an
        // orphan (demoted to a paragraph), diverging from a full parse. Padding
        // keeps the edit on the incremental splice path rather than a full parse.
        let priorSource = "# Glossary\n\nIntro paragraph with enough text to pad the document.\n\nTerm\n: Definition text here\n\nClosing paragraph with additional padding text.\n"
        let prior = parser.parse(priorSource)
        let insertionLocation = (priorSource as NSString).range(of: "Definition").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "z"
        )
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: 1)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalEqualsFullForEditInsideDefinitionTerm() {
        let priorSource = "# Glossary\n\nIntro paragraph with enough text to pad the document.\n\nTerm\n: Definition text here\n\nClosing paragraph with additional padding text.\n"
        let prior = parser.parse(priorSource)
        let insertionLocation = (priorSource as NSString).range(of: "Term").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "z"
        )
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: 1)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalResultExposesOnlyTheReparsedSliceBlocks() {
        let priorSource = "# Title\n\nBefore paragraph.\n\nMiddle paragraph.\n\nAfter paragraph.\n"
        let prior = parser.parse(priorSource)
        let insertionLocation = (priorSource as NSString).range(of: "Middle").location
        let newSource = (priorSource as NSString).replacingCharacters(
            in: NSRange(location: insertionLocation, length: 0),
            with: "Edited "
        )
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: insertionLocation, length: ("Edited " as NSString).length)
        )

        let result = parser.parseIncrementalWithSliceBlocks(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(result.document, parser.parse(newSource))

        let sliceBlocks = result.reparsedSliceBlocks ?? []
        XCTAssertFalse(sliceBlocks.isEmpty, "incremental parse should expose the blocks parsed from the safe slice")
        XCTAssertTrue(sliceBlocks.allSatisfy { NSLocationInRange($0.sourceRange.location, safeRange) })
        XCTAssertTrue(sliceBlocks.contains { block in
            (newSource as NSString).substring(with: block.sourceRange).contains("Edited Middle")
        })
        XCTAssertFalse(sliceBlocks.contains { block in
            (newSource as NSString).substring(with: block.sourceRange).contains("Before paragraph")
        })
        XCTAssertFalse(sliceBlocks.contains { block in
            (newSource as NSString).substring(with: block.sourceRange).contains("After paragraph")
        })
    }

    func testFullDocumentSafeRangeFallsBackToFullParse() {
        let priorSource = "Some text"
        let prior = parser.parse(priorSource)
        let newSource = "Different text entirely"
        let fullRange = NSRange(location: 0, length: (newSource as NSString).length)
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: fullRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testIncrementalResultMarksFullParseFallbackWithNilSliceBlocks() {
        let priorSource = "Some text"
        let prior = parser.parse(priorSource)
        let newSource = "Different text entirely"
        let fullRange = NSRange(location: 0, length: (newSource as NSString).length)

        let result = parser.parseIncrementalWithSliceBlocks(source: newSource, prior: prior, safeRange: fullRange)

        assertEquivalent(result.document, parser.parse(newSource))
        XCTAssertNil(result.reparsedSliceBlocks)
    }

    func testInsertionAtVeryStartProducesEquivalentParse() {
        let priorSource = "First line\n\nSecond line\n"
        let prior = parser.parse(priorSource)
        let newSource = "x" + priorSource
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: 0, length: 1)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }

    func testInsertionAtEndProducesEquivalentParse() {
        let priorSource = "First line\n\nSecond line\n"
        let prior = parser.parse(priorSource)
        let newSource = priorSource + "x"
        let editLocation = (priorSource as NSString).length
        let safeRange = MarkdownReparseWindowPlanner().reparseRange(
            source: newSource,
            parsedBlocks: prior.blocks,
            editRange: NSRange(location: editLocation, length: 1)
        )
        let incremental = parser.parseIncremental(source: newSource, prior: prior, safeRange: safeRange)
        assertEquivalent(incremental, parser.parse(newSource))
    }
}
