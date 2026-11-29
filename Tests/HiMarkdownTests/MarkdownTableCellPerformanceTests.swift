import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownTableCellPerformanceTests: XCTestCase {
    func testSelectingCellsInRenderedGridBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.setContentSize(NSSize(width: 720, height: 700))
        host.container.layoutSubtreeIfNeeded()
        let rows = (0..<24).map { "| 行 \($0) | Mixed **bold** and `code` | [Notes](work.md) |" }
        let source = (["| Row | Description | File |", "| --- | --- | --- |"] + rows).joined(separator: "\n")
        let view = host.container.textView
        host.container.updateText(source)
        host.container.applyMarkdownRendering(preservingSelection: true)
        let context = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        let point = NSPoint(x: context.cellFrame.midX, y: context.cellFrame.midY)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: options) {
            for _ in 0..<20 {
                XCTAssertEqual(view.tableCellEditContext(at: point)?.initialText, context.initialText)
            }
        }
    }

    /// Includes native insertion, deletion, field notifications, and wrapped
    /// layout. Document parsing/rasterization happens only on commit, outside
    /// this measurement. Run in release before comparing changes.
    func testWrappedCellTypingBenchmark() throws {
        guard ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1" else {
            throw XCTSkip("Set HIMARKDOWN_RUN_BENCHMARKS=1 to measure native cell typing.")
        }
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.setContentSize(NSSize(width: 380, height: 700))
        host.container.scrollView.scrollerStyle = .overlay
        host.container.layoutSubtreeIfNeeded()
        let source = "| Name | Value |\n| --- | --- |\n| " + String(repeating: "Wrapped cell content. ", count: 8) + "| 1 |\n\nAfter."
        let view = host.container.textView
        host.container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let context = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        let field = MarkdownTableCellField(frame: context.cellFrame)
        field.configure(host: view, context: context)
        view.addSubview(field)
        host.window.makeFirstResponder(field)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.isAutomaticTextCompletionEnabled = false
        input.isContinuousSpellCheckingEnabled = false
        input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: options) {
            for _ in 0..<100 {
                input.insertText("x", replacementRange: input.selectedRange())
                input.deleteBackward(nil)
            }
        }
        XCTAssertEqual(field.stringValue, context.initialText)
        XCTAssertEqual(Array(view.string.utf8), Array(source.utf8))
        view.dismissTableCellEditor(commit: false)
    }
}
