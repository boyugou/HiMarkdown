import Darwin
import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

/// `MarkdownEditorController` keystroke cost against document size, the iOS counterpart of
/// the macOS typing sweep: typing a character at the middle of a fixture document through the
/// delegate path (the synchronous part: gates, text storage edit, selection and content
/// callbacks) and the debounced render that follows it. Opt-in:
///
///     TEST_RUNNER_HIMARKDOWN_RUN_BENCHMARKS=1 xcodebuild ... -configuration Release \
///       ENABLE_TESTABILITY=YES -only-testing:HiMarkdown-iOSTests/MarkdownEditorTypingBenchmarkTests test
///
/// Numbers are only meaningful from a release build; instructions retired are the figure to
/// compare across runs on a shared machine.
@MainActor
final class MarkdownEditorTypingBenchmarkTests: XCTestCase {
    /// `proc_pid_rusage` is not in the iOS SDK's headers, but the simulator's process links the
    /// symbol; look it up at run time and report zero when it is missing.
    private static let procPidRusage: (@convention(c) (Int32, Int32, UnsafeMutableRawPointer?) -> Int32)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "proc_pid_rusage") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (Int32, Int32, UnsafeMutableRawPointer?) -> Int32).self)
    }()

    private static func instructionsRetired() -> UInt64 {
        guard let procPidRusage else { return 0 }
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { procPidRusage(
            getpid(),
            RUSAGE_INFO_V4,
            UnsafeMutableRawPointer($0)
        ) }
        return status == 0 ? info.ri_instructions : 0
    }

    private struct Cost {
        var milliseconds: Double
        var megaInstructions: Double
    }

    private func cost(of work: () -> Void) -> Cost {
        let instructionsStart = Self.instructionsRetired()
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        return Cost(
            milliseconds: Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1e6,
            megaInstructions: Double(Self.instructionsRetired() &- instructionsStart) / 1e6
        )
    }

    private func median(_ costs: [Cost]) -> Cost {
        let byInstructions = costs.sorted { $0.megaInstructions < $1.megaInstructions }
        return byInstructions[byInstructions.count / 2]
    }

    func testVoiceOverHeadingAndLinkNavigation() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let controller = MarkdownEditorController()
        controller.source = (0..<200)
            .map { "# Section \($0)\n\n[Details](https://example.com/\($0)) and **notes**.\n\n" }.joined()
        let view = controller.textView
        let rotors = try XCTUnwrap(view.accessibilityCustomRotors)
        let heading = try XCTUnwrap(rotors.first { $0.systemRotorType == .heading })
        let link = try XCTUnwrap(rotors.first { $0.systemRotorType == .link })
        let predicate = UIAccessibilityCustomRotorSearchPredicate()
        predicate.searchDirection = .next
        let initial = UIAccessibilityCustomRotorItemResult(targetElement: view, targetRange: nil)
        var found = 0
        func advance() {
            predicate.currentItem = initial
            for _ in 0..<12 {
                for rotor in [heading, link] {
                    guard let next = rotor.itemSearchBlock(predicate) else { return }
                    predicate.currentItem = next
                    found += 1
                }
            }
        }
        let cold = cost(of: advance)
        let warm = median((0..<3).map { _ in cost(of: advance) })
        XCTAssertEqual(found, 4 * 24)
        print(
            "ROTOR_NAV headings=200 searches=24 cold_cpu_ms=\(cold.milliseconds) warm_cpu_ms=\(warm.milliseconds) warm_instructions_m=\(warm.megaInstructions)"
        )
    }

    func testCaretMovementWithVisibleOutline() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let source = (0..<800).map { "# Section \($0)\n\nBody with **bold** and ordinary words.\n\n" }.joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Outline.md")
        let host = EditorViewController(document: MarkdownUIDocument(fileURL: url))
        host.loadViewIfNeeded()
        host.view.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        host.view.layoutIfNeeded()
        host.controller.source = source
        let previous = EditorPreferenceStore.outlineVisible
        defer { EditorPreferenceStore.outlineVisible = previous }
        host.showOutlinePanel(animated: false)
        let view = host.controller.textView
        let start = (source as NSString).range(of: "ordinary").location
        let samples = (0..<5).map { _ in
            cost {
                for offset in 0..<40 {
                    view.selectedRange = NSRange(location: start + offset % 8, length: 0)
                    host.refreshOutline()
                }
            }
        }
        let sample = median(samples)
        print(
            "OUTLINE_CARET headings=800 moves=40 cpu_ms=\(sample.milliseconds) instructions_m=\(sample.megaInstructions)"
        )
    }

    /// Opens a real UIDocument, installs its source through the editor host and
    /// lays out the first viewport. Each sample uses a fresh document and editor.
    func testOpeningDocumentCosts() async throws {
        try await measureOpeningDocument(LargeMarkdownFixture.make(byteCount: 1_000_000), label: "prose")
    }

    func testOpeningMixedScriptDocumentCosts() async throws {
        try await measureOpeningDocument(mixedScriptSource(), label: "mixed")
    }

    private func mixedScriptSource() -> String {
        let passage = """
        # 城市观察 👩🏽‍💻

        这段笔记保留了 **加粗文字**、`inline code` 和 [参考资料](https://example.com)。
        继续记录街道与建筑。Café and cafe\u{301} both appear in the source.

        > 一句引文，旁边是一个可以编辑的表格。

        | 城市 | 笔记 |
        | --- | --- |
        | 杭州 | Open file |

        """
        return String(repeating: passage, count: 1_000_000 / passage.utf8.count)
    }

    private func measureOpeningDocument(_ source: String, label: String) async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        try Data(source.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var installSamples: [Cost] = []
        var layoutSamples: [Cost] = []
        var readTimes: [Double] = []
        print("IOSOPEN \(label) begin pid \(getpid())")
        for _ in 0..<5 {
            let document = MarkdownUIDocument(fileURL: url)
            let host = EditorViewController(document: document)
            host.loadViewIfNeeded()
            host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
            host.view.layoutIfNeeded()
            let start = CACurrentMediaTime()
            let opened = await withCheckedContinuation { continuation in
                document.open { continuation.resume(returning: $0) }
            }
            readTimes.append((CACurrentMediaTime() - start) * 1_000)
            XCTAssertTrue(opened)
            let view = host.controller.textView
            XCTAssertGreaterThan(view.bounds.height, 400)
            XCTAssertGreaterThan(view.bounds.width, 200)
            installSamples.append(cost { host.controller.source = document.source })
            layoutSamples.append(cost {
                view.layoutIfNeeded()
                view.layoutManager.ensureLayout(
                    forBoundingRect: CGRect(origin: .zero, size: view.bounds.size),
                    in: view.textContainer
                )
            })
            let visible = view.layoutManager.glyphRange(
                forBoundingRect: CGRect(origin: .zero, size: view.bounds.size),
                in: view.textContainer
            )
            XCTAssertGreaterThan(visible.length, 1)
            XCTAssertLessThan(visible.length, view.textStorage.length)
            XCTAssertEqual(view.textStorage.length, (source as NSString).length)
            let closed = await withCheckedContinuation { continuation in
                document.close { continuation.resume(returning: $0) }
            }
            XCTAssertTrue(closed)
        }
        print(String(format: "IOSOPEN %@ read %.2f ms elapsed", label, readTimes.sorted()[readTimes.count / 2]))
        for (name, values) in [("install", installSamples), ("first-layout", layoutSamples)] {
            let value = median(values)
            print(String(
                format: "IOSOPEN %@ %@ %.1f ms %.1f Minstr",
                label,
                name,
                value.milliseconds,
                value.megaInstructions
            ))
        }
    }

    /// From the real editor's viewWillAppear through installation of the styled
    /// document, including UIDocument and any work performed away from UIKit.
    func testOpeningFromBrowserToEditableDocument() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let source = mixedScriptSource()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        try Data(source.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var elapsed: [Double] = []
        var mainCPU: [Double] = []
        for _ in 0..<5 {
            let host = EditorViewController(document: MarkdownUIDocument(fileURL: url))
            host.loadViewIfNeeded()
            host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
            host.view.layoutIfNeeded()
            let start = CACurrentMediaTime()
            let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            await withCheckedContinuation { continuation in
                host.onDocumentOpened = { continuation.resume() }
                host.viewWillAppear(false)
            }
            mainCPU.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1e6)
            elapsed.append((CACurrentMediaTime() - start) * 1_000)
            XCTAssertEqual(host.controller.source, source)
            XCTAssertTrue(host.controller.textView.isEditable)
            let closed = await withCheckedContinuation { continuation in
                host.flushAndCloseDocument { continuation.resume(returning: $0) }
            }
            XCTAssertTrue(closed)
        }
        print(String(
            format: "IOSOPEN browser mixed %.1f ms elapsed, %.1f ms main CPU",
            elapsed.sorted()[2],
            mainCPU.sorted()[2]
        ))
    }

    func testSavingDocumentCosts() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let source = LargeMarkdownFixture.make(byteCount: 1_000_000)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        for (label, ending) in [("LF", "\n"), ("CRLF", "\r\n")] {
            let original = source.replacingOccurrences(of: "\n", with: ending)
            try Data(original.utf8).write(to: url)
            let document = MarkdownUIDocument(fileURL: url)
            let opened = await withCheckedContinuation { continuation in
                document.open { continuation.resume(returning: $0) }
            }
            XCTAssertTrue(opened)
            var saveTimes: [Double] = []
            for index in 0..<5 {
                let suffix = "\nEdited 中文 \(index)"
                document.source = source + suffix
                document.updateChangeCount(.done)
                let start = CACurrentMediaTime()
                let saved = await withCheckedContinuation { continuation in
                    document.save(to: url, for: .forOverwriting) { continuation.resume(returning: $0) }
                }
                saveTimes.append((CACurrentMediaTime() - start) * 1_000)
                XCTAssertTrue(saved)
                let expected = original + ending + "Edited 中文 \(index)"
                XCTAssertEqual(try Data(contentsOf: url), Data(expected.utf8))
            }
            let closed = await withCheckedContinuation { continuation in
                document.close { continuation.resume(returning: $0) }
            }
            XCTAssertTrue(closed)
            print(String(format: "IOSSAVE %@ 1 MB %.2f ms elapsed", label, saveTimes.sorted()[2]))
        }
    }

    /// Separates the width-change pipeline without adding timing hooks to the
    /// controller. Parse is warm and the same native view and renderer are used;
    /// attribute fixing triggered synchronously by storage is part of apply.
    func testReadingResizeStageCosts() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        let source = LargeMarkdownFixture.make(byteCount: 1_000_000)
        var renderer = MarkdownAttributeRenderer()
        renderer.drawsActiveMathBlockPreview = false
        let document = renderer.parse(source)
        let view = MarkdownTextView()
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        view.layoutIfNeeded()
        view.textStorage.setAttributedString(renderer.render(
            document: document,
            width: view.contentWidth,
            activeRanges: [NSRange(location: 0, length: 0)]
        ))
        view.layoutManager.ensureLayout(for: view.textContainer)
        var samples: [String: [Cost]] = [:]
        for cycle in 0..<6 {
            for width: CGFloat in [620, 390] {
                let resize = cost {
                    view.frame.size.width = width
                    view.layoutIfNeeded()
                }
                var attributed = NSAttributedString()
                let generate = cost {
                    attributed = renderer.render(
                        document: document,
                        width: view.contentWidth,
                        activeRanges: [NSRange(location: 0, length: 0)]
                    )
                }
                let apply = cost {
                    view.applyRenderedAttributes(attributed, in: NSRange(location: 0, length: attributed.length))
                }
                let layout = cost {
                    view.layoutIfNeeded()
                    view.layoutManager.ensureLayout(for: view.textContainer)
                }
                if cycle > 0 {
                    for (name, sample) in [
                        ("resize", resize),
                        ("generate", generate),
                        ("apply", apply),
                        ("layout", layout)
                    ] {
                        samples[name, default: []].append(sample)
                    }
                }
            }
        }
        for name in ["resize", "generate", "apply", "layout"] {
            let result = median(try XCTUnwrap(samples[name]))
            print(String(
                format: "IOSRESIZEPHASE %@ median %.3f ms %.3f Minstr samples %@",
                name,
                result.milliseconds,
                result.megaInstructions,
                try XCTUnwrap(samples[name]).map { String(
                    format: "%.3f/%.3f",
                    $0.milliseconds,
                    $0.megaInstructions
                ) }.joined(separator: ",")
            ))
        }
        XCTAssertEqual(Array(view.textStorage.string.utf8), Array(source.utf8))
    }

    /// Native layout plus the controller's synchronous viewport callback. The
    /// centered and height cases keep the wrap width; rewrap changes it. A warm
    /// pair is followed by five measured pairs, with no keyboard or file IO.
    func testReadingViewportResizeCosts() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        for kilobytes in [100, 1000] {
            let source = LargeMarkdownFixture.make(byteCount: kilobytes * 1000)
            for (label, sizes): (String, [CGSize]) in [
                ("centered", [CGSize(width: 900, height: 800), CGSize(width: 1050, height: 800)]),
                ("height", [CGSize(width: 900, height: 600), CGSize(width: 900, height: 450)]),
                ("rewrap", [CGSize(width: 390, height: 800), CGSize(width: 620, height: 800)])
            ] {
                let controller = MarkdownEditorController()
                let view = controller.textView
                view.frame = CGRect(origin: .zero, size: sizes[0])
                controller.source = source
                view.layoutIfNeeded()
                var samples: [Cost] = []
                for cycle in 0..<6 {
                    for size in sizes.reversed() {
                        let sample = cost {
                            view.frame.size = size
                            view.layoutIfNeeded()
                            view.layoutManager.ensureLayout(for: view.textContainer)
                        }
                        if cycle > 0 { samples.append(sample) }
                    }
                }
                let result = median(samples)
                print(String(
                    format: "IOSVIEWPORT %5d KB %@ median %.3f ms %.3f Minstr samples %@",
                    kilobytes,
                    label,
                    result.milliseconds,
                    result.megaInstructions,
                    samples.map { String(format: "%.3f/%.3f", $0.milliseconds, $0.megaInstructions) }
                        .joined(separator: ",")
                ))
                XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
            }
        }
    }

    /// Rasterize the editor decorations in a warm viewport. This excludes native
    /// text, first layout, and screen compositing, and includes offscreen visits
    /// made by each drawing pass.
    func testReadingOverlayDrawCosts() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        for kilobytes in [100, 1000] {
            let controller = MarkdownEditorController()
            let view = controller.textView
            view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
            controller.source = LargeMarkdownFixture.make(byteCount: kilobytes * 1000)
            view.layoutIfNeeded()
            view.layoutManager.ensureLayout(for: view.textContainer)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let viewport = CGRect(origin: .zero, size: view.bounds.size)
            let imageRenderer = UIGraphicsImageRenderer(size: viewport.size, format: format)
            let drawPasses: [(String, (CGRect) -> Void)] = [
                ("inline-code", view.drawInlineCodeBackgrounds), ("bullets", view.drawBulletGlyphs),
                ("code-panels", view.drawCodeBlockPanels), ("quote-bars", view.drawBlockquoteBars)
            ]
            for (name, draw) in drawPasses {
                var samples: [Cost] = []
                for cycle in 0..<6 {
                    let sample = cost {
                        _ = imageRenderer.image { _ in draw(viewport) }
                    }
                    if cycle > 0 { samples.append(sample) }
                }
                let result = median(samples)
                print(String(
                    format: "IOSDRAW %d KB %@ %.1f ms %.1f Minstr",
                    kilobytes,
                    name,
                    result.milliseconds,
                    result.megaInstructions
                ))
            }
        }
    }

    /// Includes the document binding and the accessory toolbar. UIKit can call
    /// the selection delegate within the selectedRange setter. The phase names
    /// distinguish that work from the subsequent explicit delegate callback.
    func testSynchronousTypingStages() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["HIMARKDOWN_RUN_BENCHMARKS"] == "1", "benchmarks are opt-in")
        let source = LargeMarkdownFixture.make(byteCount: 1_000_000)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        let document = MarkdownUIDocument(fileURL: url)
        document.source = source
        let host = EditorViewController(document: document)
        host.loadViewIfNeeded()
        let controller = host.controller
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
        controller.source = document.source
        let ns = source as NSString
        let middle = ns.length / 2
        let word = ns.range(of: "intentionally", range: NSRange(location: middle, length: ns.length - middle))
        guard word.location != NSNotFound else { return XCTFail("Missing typing fixture word") }
        let caret = word.location + 3
        view.selectedRange = NSRange(location: caret, length: 0)
        controller.applyRendering(preservingSelection: true)

        var samples: [String: [Cost]] = [:]
        print("IOSSYNCPHASE begin pid \(getpid())")
        for _ in 0..<max(1, Int(env["HIMARKDOWN_TYPING_PROFILE_PAIRS"] ?? "") ?? 6) {
            for (length, replacement) in [(0, "x"), (1, "")] {
                let edit = NSRange(location: caret, length: length)
                let action = replacement.isEmpty ? "delete" : "insert"
                samples[action + "-gate", default: []].append(cost {
                    XCTAssertTrue(controller.textView(view, shouldChangeTextIn: edit, replacementText: replacement))
                })
                samples[action + "-storage", default: []].append(cost {
                    view.textStorage.replaceCharacters(in: edit, with: replacement)
                })
                samples[action + "-set-selection", default: []].append(cost {
                    view.selectedRange = NSRange(location: caret + replacement.utf16.count, length: 0)
                })
                samples[action + "-content-delegate", default: []].append(cost { controller.textViewDidChange(view) })
                samples[action + "-selection-delegate", default: []]
                    .append(cost { controller.textViewDidChangeSelection(view) })
                samples[action + "-render", default: []]
                    .append(cost { controller.applyRendering(preservingSelection: true) })
            }
        }
        for name in samples.keys.sorted() {
            let value = median(try XCTUnwrap(samples[name]))
            print(String(
                format: "IOSSYNCPHASE %@ %.3f ms %.3f Minstr",
                name,
                value.milliseconds,
                value.megaInstructions
            ))
        }
        XCTAssertEqual(Array(host.controller.source.utf8), Array(source.utf8))
        XCTAssertEqual(Array(document.source.utf8), Array(source.utf8))
    }

    func testTypingCostAgainstDocumentSize() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1",
            "benchmarks are opt-in"
        )
        for kilobytes in [20, 100, 500, 1000] {
            let source = LargeMarkdownFixture.make(byteCount: kilobytes * 1000)
            let controller = MarkdownEditorController()
            controller.textView.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
            let open = cost {
                controller.source = source
                controller.applyRendering(preservingSelection: false)
            }

            let textView = controller.textView
            let ns = source as NSString
            let start = ns.length / 2
            let found = ns.range(
                of: "intentionally",
                options: [],
                range: NSRange(location: start, length: ns.length - start)
            )
            let position = found.location + 3

            var synchronous: [Cost] = []
            var render: [Cost] = []
            for _ in 0..<6 {
                let typedRange = NSRange(location: position, length: 0)
                textView.selectedRange = typedRange
                synchronous.append(cost {
                    _ = controller.textView(textView, shouldChangeTextIn: typedRange, replacementText: "x")
                    textView.textStorage.replaceCharacters(in: typedRange, with: "x")
                    textView.selectedRange = NSRange(location: position + 1, length: 0)
                    controller.textViewDidChange(textView)
                    controller.textViewDidChangeSelection(textView)
                })
                render.append(cost { controller.applyRendering(preservingSelection: true) })

                let deletedRange = NSRange(location: position, length: 1)
                synchronous.append(cost {
                    _ = controller.textView(textView, shouldChangeTextIn: deletedRange, replacementText: "")
                    textView.textStorage.replaceCharacters(in: deletedRange, with: "")
                    textView.selectedRange = NSRange(location: position, length: 0)
                    controller.textViewDidChange(textView)
                    controller.textViewDidChangeSelection(textView)
                })
                render.append(cost { controller.applyRendering(preservingSelection: true) })
            }
            let sync = median(synchronous)
            let rendered = median(render)
            print(String(
                format: "IOSBENCH %5d KB  open %9.1f ms %9.1f Minstr | keystroke sync %7.1f ms %8.1f Minstr | debounced render %8.1f ms %9.1f Minstr",
                kilobytes, open.milliseconds, open.megaInstructions, sync.milliseconds, sync.megaInstructions,
                rendered.milliseconds, rendered.megaInstructions
            ))
        }
    }
}
