import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownPerformanceBenchmarks: XCTestCase {
    /// Wall time plus CPU time, cycles, and instructions retired. The shared build
    /// machine is often loaded, which inflates and scatters wall time; instructions
    /// retired barely move with load, so use it to compare a change before and after.
    static var benchmarkMetrics: [XCTMetric] {
        [XCTClockMetric(), XCTCPUMetric()]
    }

    func testParserOneMegabyteBenchmark() throws {
        try measureParserBenchmark(named: "1 MB")
    }

    func testRendererOneMegabyteBenchmark() throws {
        try measureRendererBenchmark(named: "1 MB")
    }

    @MainActor
    func testRedundantRendererOneMegabyteBenchmark() throws {
        try measureRedundantRendererBenchmark(named: "1 MB")
    }

    func testLoadOneMegabyteBenchmark() throws {
        try measureLoadBenchmark(named: "1 MB")
    }

    func testSaveOneMegabyteBenchmark() throws {
        try measureSaveBenchmark(named: "1 MB")
    }

    func testSaveEditedOneMegabyteBenchmark() throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: "1 MB"))
        let url = try makeTemporaryDirectory().appendingPathComponent("Editing.md")
        try Data(source.utf8).write(to: url)
        let service = MarkdownFileService()
        var document = try service.load(url)
        let edits = [source + "\nFirst edit", source + "\nSecond edit"]
        var index = 0
        var capturedError: Error?
        // A loaded document checks its previous saved snapshot against disk
        // before overwriting. Keep that check in the timed path on every edit.
        measure(metrics: Self.benchmarkMetrics) {
            document.text = edits[index]
            index = 1 - index
            do {
                try service.save(&document, to: url)
            } catch {
                capturedError = error
            }
        }
        if let capturedError { throw capturedError }
        XCTAssertEqual(try Data(contentsOf: url), Data(document.text.utf8))
    }

    func testSearchOneMegabyteBenchmark() throws {
        try measureSearchBenchmark(named: "1 MB")
    }

    @MainActor
    func testScrollOneMegabyteBenchmark() throws {
        try measureScrollBenchmark(named: "1 MB")
    }

    func testInputOneMegabyteBenchmark() throws {
        try measureInputBenchmark(named: "1 MB")
    }

    func testInputRenderOneMegabyteBenchmark() throws {
        try measureInputRenderBenchmark(named: "1 MB")
    }

    @MainActor
    func testLiveInputRenderOneMegabyteBenchmark() throws {
        try measureLiveInputRenderBenchmark(named: "1 MB")
    }

    @MainActor
    func testEditInvalidationOneMegabyteBenchmark() throws {
        try measureEditInvalidationBenchmark(named: "1 MB")
    }

    @MainActor
    func testRenderApplicationOneMegabyteBenchmark() throws {
        try measureRenderApplicationBenchmark(named: "1 MB")
    }

    func testDeleteOneMegabyteBenchmark() throws {
        try measureDeleteBenchmark(named: "1 MB")
    }

    func testParserFiveMegabyteBenchmark() throws {
        try measureParserBenchmark(named: "5 MB")
    }

    func testRendererFiveMegabyteBenchmark() throws {
        try measureRendererBenchmark(named: "5 MB")
    }

    @MainActor
    func testRedundantRendererFiveMegabyteBenchmark() throws {
        try measureRedundantRendererBenchmark(named: "5 MB")
    }

    func testLoadFiveMegabyteBenchmark() throws {
        try measureLoadBenchmark(named: "5 MB")
    }

    func testSaveFiveMegabyteBenchmark() throws {
        try measureSaveBenchmark(named: "5 MB")
    }

    func testSearchFiveMegabyteBenchmark() throws {
        try measureSearchBenchmark(named: "5 MB")
    }

    @MainActor
    func testScrollFiveMegabyteBenchmark() throws {
        try measureScrollBenchmark(named: "5 MB")
    }

    func testInputFiveMegabyteBenchmark() throws {
        try measureInputBenchmark(named: "5 MB")
    }

    func testInputRenderFiveMegabyteBenchmark() throws {
        try measureInputRenderBenchmark(named: "5 MB")
    }

    @MainActor
    func testLiveInputRenderFiveMegabyteBenchmark() throws {
        try measureLiveInputRenderBenchmark(named: "5 MB")
    }

    @MainActor
    func testEditInvalidationFiveMegabyteBenchmark() throws {
        try measureEditInvalidationBenchmark(named: "5 MB")
    }

    @MainActor
    func testRenderApplicationFiveMegabyteBenchmark() throws {
        try measureRenderApplicationBenchmark(named: "5 MB")
    }

    func testDeleteFiveMegabyteBenchmark() throws {
        try measureDeleteBenchmark(named: "5 MB")
    }

    func testParserTenMegabyteBenchmark() throws {
        try measureParserBenchmark(named: "10 MB")
    }

    func testRendererTenMegabyteBenchmark() throws {
        try measureRendererBenchmark(named: "10 MB")
    }

    @MainActor
    func testRedundantRendererTenMegabyteBenchmark() throws {
        try measureRedundantRendererBenchmark(named: "10 MB")
    }

    func testLoadTenMegabyteBenchmark() throws {
        try measureLoadBenchmark(named: "10 MB")
    }

    func testSaveTenMegabyteBenchmark() throws {
        try measureSaveBenchmark(named: "10 MB")
    }

    func testSearchTenMegabyteBenchmark() throws {
        try measureSearchBenchmark(named: "10 MB")
    }

    @MainActor
    func testScrollTenMegabyteBenchmark() throws {
        try measureScrollBenchmark(named: "10 MB")
    }

    func testInputTenMegabyteBenchmark() throws {
        try measureInputBenchmark(named: "10 MB")
    }

    func testInputRenderTenMegabyteBenchmark() throws {
        try measureInputRenderBenchmark(named: "10 MB")
    }

    @MainActor
    func testLiveInputRenderTenMegabyteBenchmark() throws {
        try measureLiveInputRenderBenchmark(named: "10 MB")
    }

    @MainActor
    func testEditInvalidationTenMegabyteBenchmark() throws {
        try measureEditInvalidationBenchmark(named: "10 MB")
    }

    @MainActor
    func testRenderApplicationTenMegabyteBenchmark() throws {
        try measureRenderApplicationBenchmark(named: "10 MB")
    }

    func testDeleteTenMegabyteBenchmark() throws {
        try measureDeleteBenchmark(named: "10 MB")
    }

    private func measureParserBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let parser = MarkdownParser()

        measure(metrics: Self.benchmarkMetrics) {
            _ = parser.parse(source)
        }
    }

    private func measureRendererBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let renderer = MarkdownAttributeRenderer()

        measure(metrics: Self.benchmarkMetrics) {
            _ = renderer.render(source, width: 900)
        }
    }

    @MainActor
    private func measureRedundantRendererBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)

        measure(metrics: Self.benchmarkMetrics) {
            container.applyMarkdownRendering(preservingSelection: true)
        }
    }

    private func measureLoadBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let url = try makeTemporaryMarkdownFile(named: name)
        let service = MarkdownFileService()
        var capturedError: Error?

        measure(metrics: Self.benchmarkMetrics) {
            do {
                _ = try service.load(url)
            } catch {
                capturedError = error
            }
        }

        if let capturedError {
            throw capturedError
        }
    }

    private func measureSaveBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Benchmark.md")
        let service = MarkdownFileService()
        var capturedError: Error?

        measure(metrics: Self.benchmarkMetrics) {
            var document = MarkdownDocument(
                displayName: "Benchmark.md",
                text: source,
                fileURL: url,
                savedText: "",
                loadedFileModificationDate: nil
            )
            do {
                try service.save(&document, to: url)
            } catch {
                capturedError = error
            }
        }

        if let capturedError {
            throw capturedError
        }
    }

    private func measureSearchBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name)) as NSString

        measure(metrics: Self.benchmarkMetrics) {
            _ = source.range(of: "reference link", options: [.caseInsensitive, .backwards])
        }
    }

    @MainActor
    private func measureScrollBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let sourceLength = (source as NSString).length
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let scrollLocations = [
            sourceLength / 5,
            sourceLength * 2 / 5,
            sourceLength * 3 / 5,
            sourceLength * 4 / 5
        ]

        measure(metrics: Self.benchmarkMetrics) {
            for location in scrollLocations {
                container.scrollToRange(NSRange(location: location, length: 0))
            }
        }
    }

    private func measureInputBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let insertion = "\nA new sentence typed into the middle of a large Markdown document.\n"

        measure(metrics: Self.benchmarkMetrics) {
            let mutableSource = NSMutableString(string: source)
            let insertionIndex = mutableSource.length / 2
            mutableSource.insert(insertion, at: insertionIndex)
        }
    }

    private func measureInputRenderBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let insertion = "\n- [ ] A task marker typed into the middle of a large Markdown document.\n"
        let renderer = MarkdownAttributeRenderer()

        measure(metrics: Self.benchmarkMetrics) {
            let mutableSource = NSMutableString(string: source)
            let insertionIndex = mutableSource.length / 2
            mutableSource.insert(insertion, at: insertionIndex)
            _ = renderer.render(mutableSource as String, width: 900, activeRanges: [
                NSRange(location: insertionIndex + insertion.utf16.count, length: 0)
            ])
        }
    }

    @MainActor
    private func measureLiveInputRenderBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)

        let insertion = "x"
        let insertionLocation = (source as NSString).length / 2
        var isInserted = false

        measure(metrics: Self.benchmarkMetrics) {
            let editRange: NSRange
            if isInserted {
                editRange = NSRange(location: insertionLocation, length: insertion.utf16.count)
                container.textView.textStorage?.replaceCharacters(in: editRange, with: "")
                container.textView.setSelectedRange(NSRange(location: insertionLocation, length: 0))
                isInserted = false
            } else {
                editRange = NSRange(location: insertionLocation, length: 0)
                container.textView.textStorage?.replaceCharacters(in: editRange, with: insertion)
                container.textView.setSelectedRange(NSRange(
                    location: insertionLocation + insertion.utf16.count,
                    length: 0
                ))
                isInserted = true
            }
            container.recordPendingSourceEdit(affectedRange: editRange)
            container.applyMarkdownRendering(preservingSelection: true)
        }
    }

    @MainActor
    private func measureEditInvalidationBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let sourceLength = (source as NSString).length
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        let editLocation = sourceLength / 2

        measure(metrics: Self.benchmarkMetrics) {
            container.clearRenderInvalidationState()
            container.recordPendingSourceEdit(affectedRange: NSRange(location: editLocation, length: 1))
        }
    }

    @MainActor
    private func measureRenderApplicationBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)

        let sourceLength = (source as NSString).length
        let editLocation = sourceLength / 2
        container.textView.setSelectedRange(NSRange(location: editLocation + 1, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let editedSource = NSMutableString(string: source)
        editedSource.replaceCharacters(in: NSRange(location: editLocation, length: 1), with: "x")
        let editedText = editedSource as String
        let editedAttributed = container.renderer.render(
            editedText,
            width: container.bounds.width,
            activeRanges: [NSRange(location: editLocation + 1, length: 0)]
        )
        let snapshot = RenderSnapshot(
            text: editedText,
            width: container.bounds.width,
            activeRanges: [NSRange(location: editLocation + 1, length: 0)],
            imageBaseURL: nil,
            renderSettings: container.renderSettings,
            sourceCodeMode: false,
            focusMode: false,
            activeLineHighlight: container.activeLineHighlightEnabled
        )
        let previousSnapshot = container.lastRenderedSnapshot
        let pendingRange = try XCTUnwrap(
            SourceLineIndex(editedText).affectedFullLineRange(
                for: NSRange(location: editLocation, length: 1)
            )
        )
        container.textView.string = editedText

        measure(metrics: Self.benchmarkMetrics) {
            container.pendingReparseRange = pendingRange
            container.applyRenderedTextStorage(
                editedAttributed,
                snapshot: snapshot,
                previousSnapshot: previousSnapshot
            )
        }
    }

    private func measureDeleteBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))

        measure(metrics: Self.benchmarkMetrics) {
            let mutableSource = NSMutableString(string: source)
            let deleteLocation = max(0, (mutableSource.length / 2) - 60)
            let deleteLength = min(120, mutableSource.length - deleteLocation)
            mutableSource.deleteCharacters(in: NSRange(location: deleteLocation, length: deleteLength))
        }
    }

    func byteCount(for name: String) throws -> Int {
        guard let size = MarkdownPerformanceBenchmarkPlan.documentSizes.first(where: { $0.name == name }) else {
            XCTFail("Missing benchmark size: \(name)")
            throw BenchmarkLookupError.missingSize
        }

        return size.byteCount
    }

    private func makeTemporaryMarkdownFile(named name: String) throws -> URL {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Benchmark.md")
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        try source.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownBenchmarks", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func runOnlyWhenBenchmarksEnabled(
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        guard ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1" else {
            throw XCTSkip("Set HIMARKDOWN_RUN_BENCHMARKS=1 to run long-document benchmarks.", file: file, line: line)
        }
    }

    private enum BenchmarkLookupError: Error {
        case missingSize
    }

    // MARK: - Keystroke-adjacent workloads

    func testStatisticsOneMegabyteBenchmark() throws { try measureStatisticsBenchmark(named: "1 MB") }
    func testStatisticsFiveMegabyteBenchmark() throws { try measureStatisticsBenchmark(named: "5 MB") }
    func testStatisticsTenMegabyteBenchmark() throws { try measureStatisticsBenchmark(named: "10 MB") }

    @MainActor
    func testSelectionRenderOneMegabyteBenchmark() throws { try measureSelectionRenderBenchmark(named: "1 MB") }
    @MainActor
    func testSelectionRenderFiveMegabyteBenchmark() throws { try measureSelectionRenderBenchmark(named: "5 MB") }
    @MainActor
    func testSelectionRenderTenMegabyteBenchmark() throws { try measureSelectionRenderBenchmark(named: "10 MB") }

    func testReturnKeyOneMegabyteBenchmark() throws { try measureReturnKeyBenchmark(named: "1 MB") }
    func testReturnKeyFiveMegabyteBenchmark() throws { try measureReturnKeyBenchmark(named: "5 MB") }
    func testReturnKeyTenMegabyteBenchmark() throws { try measureReturnKeyBenchmark(named: "10 MB") }

    @MainActor
    func testOpenOneMegabyteBenchmark() throws { try measureOpenBenchmark(named: "1 MB") }
    @MainActor
    func testOpenFiveMegabyteBenchmark() throws { try measureOpenBenchmark(named: "5 MB") }
    @MainActor
    func testOpenTenMegabyteBenchmark() throws { try measureOpenBenchmark(named: "10 MB") }

    @MainActor
    func testLiveInputRenderEndOneMegabyteBenchmark() throws { try measureLiveInputRenderEndBenchmark(named: "1 MB") }
    @MainActor
    func testLiveInputRenderEndFiveMegabyteBenchmark() throws { try measureLiveInputRenderEndBenchmark(named: "5 MB") }
    @MainActor
    func testLiveInputRenderEndTenMegabyteBenchmark() throws { try measureLiveInputRenderEndBenchmark(named: "10 MB") }

    /// The status-path computation (full parse + plain-content extraction +
    /// counting passes) — debounced off the keystroke path in the app, but its
    /// absolute cost bounds how stale the status line runs after typing stops.
    private func measureStatisticsBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))

        measure(metrics: Self.benchmarkMetrics) {
            _ = DocumentStatistics.compute(for: source)
        }
    }

    /// An arrow-key cursor move: a selection-only render with unchanged text,
    /// alternating between two caret positions so every iteration really
    /// re-renders (the snapshot short-circuit sees a changed selection).
    @MainActor
    private func measureSelectionRenderBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        let sourceLength = (source as NSString).length
        var flip = false

        measure(metrics: Self.benchmarkMetrics) {
            let location = flip ? sourceLength / 2 : sourceLength / 2 + 1
            flip.toggle()
            container.textView.setSelectedRange(NSRange(location: location, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
        }
    }

    /// Deriving the Return edit with the caret at the end of the document —
    /// the worst case for the open-fence/math prefix scans on the Return path.
    private func measureReturnKeyBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let caret = NSRange(location: (source as NSString).length - 1, length: 0)

        measure(metrics: Self.benchmarkMetrics) {
            _ = MarkdownBlockEditor.returnEdit(text: source, selectedRange: caret)
        }
    }

    /// Open-to-first-styled-paint: a fresh container receiving the document,
    /// covering the synchronous parse + render + setAttributedString the user
    /// waits behind before typing.
    @MainActor
    private func measureOpenBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))

        measure(metrics: Self.benchmarkMetrics) {
            let container = MarkdownTextViewContainer()
            container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
            container.updateText(source)
        }
    }

    /// `Live Input Render` with the edit at the END of the document: linear
    /// block/span scans are worst there, which the mid-document variant halves.
    @MainActor
    private func measureLiveInputRenderEndBenchmark(named name: String) throws {
        try runOnlyWhenBenchmarksEnabled()
        let source = LargeMarkdownFixture.make(byteCount: try byteCount(for: name))
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)

        let insertion = "x"
        let insertionLocation = (source as NSString).length - 2
        var isInserted = false

        measure(metrics: Self.benchmarkMetrics) {
            let editRange: NSRange
            if isInserted {
                editRange = NSRange(location: insertionLocation, length: insertion.utf16.count)
                container.textView.textStorage?.replaceCharacters(in: editRange, with: "")
                container.textView.setSelectedRange(NSRange(location: insertionLocation, length: 0))
                isInserted = false
            } else {
                editRange = NSRange(location: insertionLocation, length: 0)
                container.textView.textStorage?.replaceCharacters(in: editRange, with: insertion)
                container.textView.setSelectedRange(NSRange(
                    location: insertionLocation + insertion.utf16.count,
                    length: 0
                ))
                isInserted = true
            }
            container.recordPendingSourceEdit(affectedRange: editRange)
            container.applyMarkdownRendering(preservingSelection: true)
        }
    }
}
