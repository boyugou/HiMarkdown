import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Regression guard: pasting / inserting text that spans several lines must not
/// drop interior lines from the incrementally-spliced parse. The incremental
/// reparse window is derived from the pre-edit affected range, which can't
/// convey how many new lines an insert adds, so a multi-line insert must force
/// a full reparse — otherwise a fully-interior inserted line is covered by no
/// block and renders unstyled / stale.
@MainActor
final class MarkdownMultiLineInsertReparseTests: XCTestCase {
    func testInsertSpansMultipleLinesThreshold() {
        // One line break (Return, continuation, line move) stays incremental.
        XCTAssertFalse(MarkdownTextViewContainer.insertSpansMultipleLines(""))
        XCTAssertFalse(MarkdownTextViewContainer.insertSpansMultipleLines("- "))
        XCTAssertFalse(MarkdownTextViewContainer.insertSpansMultipleLines("\n"))
        XCTAssertFalse(MarkdownTextViewContainer.insertSpansMultipleLines("\n- "))
        XCTAssertFalse(MarkdownTextViewContainer.insertSpansMultipleLines("X\nY"))
        // Two or more breaks (a fully-interior new line) forces a full reparse.
        XCTAssertTrue(MarkdownTextViewContainer.insertSpansMultipleLines("A\nB\nC"))
        XCTAssertTrue(MarkdownTextViewContainer.insertSpansMultipleLines("A\r\nB\r\nC"))
    }

    func testMultiLineInsertKeepsAllBlocks() {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        // A large document so the incremental reparse window is a small fraction
        // of it (small docs take parseIncremental's full-parse fallback and would
        // mask the bug). 300 single-newline-separated lines.
        var big = ""
        for i in 0..<300 { big += "Paragraph line number \(i) with some words.\n" }
        container.updateText(big)
        container.applyMarkdownRendering(preservingSelection: true)

        // Insert at the END of line 150's content (before its newline): the
        // reparse window equals that line's length, so later inserted lines fall
        // past it — exactly the scenario the incremental splice drops.
        let marker = "number 150 with some words."
        let location = (container.textView.string as NSString).range(of: marker).location + (marker as NSString).length
        container.apply(
            replacementString: "NEWA\nNEWB\nNEWC",
            replacementRange: NSRange(location: location, length: 0),
            selectedRangeAfterEdit: NSRange(location: location, length: 0)
        )
        container.applyMarkdownRendering(preservingSelection: true)

        let document = container.lastRenderedDocument
        XCTAssertNotNil(document)
        guard let document else { return }

        // The incrementally-resolved block list must equal a fresh full parse —
        // no interior inserted line dropped.
        let fresh = MarkdownParser().parse(document.source)
        XCTAssertEqual(
            document.blocks.count,
            fresh.blocks.count,
            "incremental parse block count diverged from a full parse after a multi-line insert"
        )

        // Each inserted line must be covered by some block.
        let source = document.source as NSString
        for needle in ["NEWA", "NEWB", "NEWC"] {
            let range = source.range(of: needle)
            XCTAssertTrue(
                document.blocks.contains { NSLocationInRange(range.location, $0.sourceRange) },
                "no block covers inserted line \(needle)"
            )
        }
    }
}
