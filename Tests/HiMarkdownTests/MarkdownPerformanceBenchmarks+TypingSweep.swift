import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// `Typing Sweep`: at each of ~40 positions spread across the document, move the caret there
/// (the selection-only render a click, Find Next, or an outline jump triggers), then type one
/// character and delete it. A single mid-document edit (`Live Input Render`) can sit on the
/// fast path while other positions fall back to a full parse; the sweep's mean and tail expose
/// that. Caret jumps and keystrokes are reported as separate distributions, because a jump
/// across the document and a keystroke are different costs.
extension MarkdownPerformanceBenchmarks {
    @MainActor func testTypingSweepOneMegabyteBenchmark() throws { try measureTypingSweepBenchmark(named: "1 MB") }
    @MainActor func testTypingSweepFiveMegabyteBenchmark() throws { try measureTypingSweepBenchmark(named: "5 MB") }
    @MainActor func testTypingSweepTenMegabyteBenchmark() throws { try measureTypingSweepBenchmark(named: "10 MB") }

    @MainActor
    private func measureTypingSweepBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        // HIMARKDOWN_CONTIGUOUS_LAYOUT=1 measures the sweep with the layout manager's default
        // contiguous layout, to price the non-contiguous mode the editor runs.
        MarkdownTextView.usesNonContiguousLayout = ProcessInfo.processInfo
            .environment["HIMARKDOWN_CONTIGUOUS_LAYOUT"] != "1"
        defer { MarkdownTextView.usesNonContiguousLayout = true }
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let positions = TypingSweep.positions(in: source as NSString, slots: 10)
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

        var jumps = TypingSweep.Samples()
        var keystrokes = TypingSweep.Samples()
        func sweep() {
            let ns = source as NSString
            for location in positions {
                let context = ns.substring(with: NSRange(location: location - 3, length: 12)).debugDescription
                jumps.record("jump   to \(location) \(context)") {
                    container.textView.setSelectedRange(NSRange(location: location, length: 0))
                    container.applyMarkdownRendering(preservingSelection: true)
                }
                keystrokes.record("type   at \(location) \(context)") { render(
                    replacing: NSRange(location: location, length: 0),
                    with: "x",
                    caretAt: location + 1
                ) }
                keystrokes.record("delete at \(location) \(context)") { render(
                    replacing: NSRange(location: location, length: 1),
                    with: "",
                    caretAt: location
                ) }
            }
        }
        // One untimed pass first. Without a window nothing is laid out until the first caret
        // moves and edits reach each region, and the layout manager then lays out the document
        // in chunks; that one-off cost is not a per-keystroke cost and would otherwise land in
        // the first measured iteration.
        sweep()
        jumps = TypingSweep.Samples()
        keystrokes = TypingSweep.Samples()
        measure(metrics: Self.benchmarkMetrics) { sweep() }
        print(jumps.summary(label: "\(name) caret jumps"))
        print(keystrokes.summary(label: "\(name) keystrokes"))
        print("  parses: \(container.parseStatistics)")
    }
}
