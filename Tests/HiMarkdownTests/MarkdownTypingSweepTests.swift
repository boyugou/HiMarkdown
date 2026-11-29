import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Ordinary typing must splice a slice of the parse, not re-parse the document.
/// A fallback is invisible in a small file and costs hundreds of milliseconds per
/// keystroke in a large one, so this counts fallbacks instead of timing them.
@MainActor
final class MarkdownTypingSweepTests: XCTestCase {
    func testTypingInsideWordsAcrossALargeDocumentNeverFallsBackToAFullParse() {
        let source = LargeMarkdownFixture.make(byteCount: 150_000)
        let ns = source as NSString
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        func render(replacing range: NSRange, with text: String, caretAt caret: Int) {
            container.textView.textStorage?.replaceCharacters(in: range, with: text)
            container.textView.setSelectedRange(NSRange(location: caret, length: 0))
            container.recordPendingSourceEdit(affectedRange: range)
            container.applyMarkdownRendering(preservingSelection: true)
        }

        func assertSpliced(_ action: String, at location: Int, context: String, since before: ParseStatistics) {
            XCTAssertEqual(
                container.parseStatistics.fullParses, before.fullParses,
                "\(action) at \(location) in \(context) re-parsed the whole document"
            )
            XCTAssertEqual(
                container.parseStatistics.nestedFullScans, before.nestedFullScans,
                "\(action) at \(location) in \(context) rescanned nested spans over the whole document"
            )
        }

        let locations = TypingSweep.positions(in: ns, slots: 8)
        for location in locations {
            let context = ns.substring(with: NSRange(location: location - 3, length: 12)).debugDescription

            let beforeInsert = container.parseStatistics
            render(replacing: NSRange(location: location, length: 0), with: "x", caretAt: location + 1)
            assertSpliced("typing", at: location, context: context, since: beforeInsert)

            let beforeDelete = container.parseStatistics
            render(replacing: NSRange(location: location, length: 1), with: "", caretAt: location)
            assertSpliced("deleting", at: location, context: context, since: beforeDelete)
        }

        XCTAssertGreaterThanOrEqual(locations.count, 24, "the sweep must exercise many positions")
        XCTAssertGreaterThanOrEqual(
            container.parseStatistics.incrementalParses, locations.count * 2,
            "every edit should have been spliced; the counter must move"
        )
        XCTAssertEqual(container.textView.string, source, "the sweep must leave the text unchanged")
    }
}
