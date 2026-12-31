import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Random caret moves and edits. After every step the live container, which renders only the
/// windows that changed, must be styled exactly like a fresh full render of the same text and
/// selection. A failure prints its chain seed. `RandomEditChain.requested` lists the environment
/// variables that replay one chain or run many:
///   HIMARKDOWN_RENDER_CHAIN_COUNT=2000 HIMARKDOWN_RENDER_CHAIN_STEPS=20 \
///     swift test --filter MarkdownWindowedRenderFuzzTests
@MainActor
final class MarkdownWindowedRenderFuzzTests: XCTestCase {
    func testDistantEditsAmongMixedScriptListsAndInlineCode() {
        // Prompted by a freeze when the caret jumped from a quote to the
        // far end of a document containing Hebrew, CJK and joined emoji.
        // Inserting 你 next to the closing emphasis marker hung in TextKit.
        if let failure = runChain(seed: 5_032_123_338_964_769_118, style: .longRun, steps: 20) {
            XCTFail(failure)
        }
    }

    func testRandomChainsMatchFullRenders() {
        let (seeds, steps) = RandomEditChain.requested(count: 6, steps: 12)
        let start = Date()
        for style in RandomEditChain.Style.allCases {
            for (index, seed) in seeds.enumerated() {
                // Otherwise every editor stays in memory until the last chain ends.
                if let failure = autoreleasepool(invoking: { runChain(seed: seed, style: style, steps: steps) }) {
                    XCTFail(failure)
                    return
                }
                guard index % 50 == 49 else { continue }
                let progress = "\(style): \(index + 1) chains, \(Int(-start.timeIntervalSinceNow)) s\n"
                FileHandle.standardError.write(Data(progress.utf8))
            }
        }
    }

    private func makeContainer() -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        return container
    }

    /// The rows that a table shows as source because the caret is in it.
    private func showsTableSource(_ container: MarkdownTextViewContainer) -> [NSRange] {
        guard let storage = container.textView.textStorage else { return [] }
        var ranges: [NSRange] = []
        storage.enumerateAttribute(.hiMarkdownLiteralTable, in: NSRange(location: 0, length: storage.length)) {
            value, range, _ in
            if value != nil { ranges.append(range) }
        }
        return ranges
    }

    /// One independent chain; returns a failure dump, or nil when every step matched.
    private func runChain(seed: UInt64, style: RandomEditChain.Style, steps: Int) -> String? {
        // A hang cannot print a failure dump. Write the replay key before
        // entering AppKit, without buffering it in stdout.
        let reportsSteps = ProcessInfo.processInfo.environment["HIMARKDOWN_RENDER_CHAIN_PROGRESS"] == "1"
        func report(_ step: Int?) {
            guard reportsSteps else { return }
            let progress = "Rendering \(style) seed \(seed) step \(step.map(String.init) ?? "initial")\n"
            FileHandle.standardError.write(Data(progress.utf8))
        }
        report(nil)
        var chain = RandomEditChain(seed: seed, style: style)
        let initial = chain.document()

        let live = makeContainer()
        let reference = makeContainer()
        // Edits go through the text view and its delegate, as from the keyboard.
        // The storage reports them differently from a direct change.
        let coordinator = MarkdownEditorCoordinator(text: .constant(initial))
        defer { withExtendedLifetime(coordinator) {} }
        live.textView.delegate = coordinator
        live.updateText(initial)
        live.applyMarkdownRendering(preservingSelection: true)
        // The replaced text is not selected first: a selection inside a table
        // shows its source until the caret leaves, unlike in a new document.
        func type(_ text: String, replacing range: NSRange) {
            live.textView.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
            live.textView.insertText(text, replacementRange: range)
        }

        for step in 0..<steps {
            guard let action = chain.step(in: live.textView.string as NSString) else { continue }
            report(step)
            switch action {
            case let .select(range): live.textView.setSelectedRange(range)
            case let .replace(range, text, _): type(text, replacing: range)
            }
            if chain.continuesAtOnce(), step < steps - 1 { continue }
            live.applyMarkdownRendering(preservingSelection: true)

            let current = live.textView.string
            reference.updateText(current)
            reference.textView.setSelectedRange(live.textView.selectedRange())
            reference.clearLastRenderedParseState()
            reference.applyMarkdownRendering(preservingSelection: true)
            if ProcessInfo.processInfo.environment["HIMARKDOWN_RENDER_CHAIN_WARM_REFERENCE"] == "1" {
                reference.clearLastRenderedParseState()
                reference.applyMarkdownRendering(preservingSelection: true)
            }
            // AppKit normalizes a caret that lands on a collapsed separator line when the selection
            // changes; the live container set its caret mid-edit, before that line was collapsed,
            // so it keeps the raw position. Give it the normalized one, as the next selection
            // event would, so both containers describe the same selection.
            if reference.textView.selectedRange() != live.textView.selectedRange() {
                live.textView.setSelectedRange(reference.textView.selectedRange())
                live.applyMarkdownRendering(preservingSelection: true)
                // The reference was rendered for the raw position.
                reference.textView.setSelectedRange(live.textView.selectedRange())
                reference.clearLastRenderedParseState()
                reference.applyMarkdownRendering(preservingSelection: true)
            }
            // A table shows its source or its grid depending on where the caret came from, and
            // AppKit styles a line ending with the combining mark after it. A new document
            // cannot repeat either.
            if showsTableSource(live) != showsTableSource(reference) || current.contains("\n\u{301}") { continue }
            guard let liveStorage = live.textView.textStorage, let fullStorage = reference.textView.textStorage else {
                return "chain seed \(seed): missing storage"
            }
            if let index = RenderFingerprint.splitCharacter(in: liveStorage) {
                let near = (current as NSString).substring(from: max(0, index - 24)).prefix(60)
                return "\(style) chain seed \(seed) step \(step) (\(action)) splits a character at \(index) near \(near.debugDescription)"
            }
            if let divergence = RenderFingerprint.firstDivergence(liveStorage, fullStorage) {
                let ns = current as NSString
                let start = max(0, divergence.index - 24)
                let around = ns.substring(with: NSRange(location: start, length: min(72, ns.length - start)))
                func blocks(_ container: MarkdownTextViewContainer) -> String {
                    let probe = NSRange(location: max(0, divergence.index - 1), length: 3)
                    return (container.lastRenderedDocument?.blocks ?? [])
                        .filter { NSIntersectionRange($0.sourceRange, probe).length > 0 || NSLocationInRange(
                            probe.location,
                            $0.sourceRange
                        ) }
                        .map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }
                        .joined(separator: " ")
                }
                func spans(_ container: MarkdownTextViewContainer) -> String {
                    let probe = NSRange(location: max(0, divergence.index - 1), length: 3)
                    return (container.lastRenderedDocument?.spans ?? [])
                        .filter { NSIntersectionRange($0.sourceRange, probe).length > 0 }
                        .map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }
                        .joined(separator: " ")
                }
                func nested(_ container: MarkdownTextViewContainer) -> String {
                    let probe = NSRange(location: max(0, divergence.index - 1), length: 3)
                    let all = (container.lastRenderedNestedEmphasisSpans ?? []) +
                        (container.lastRenderedNestedLinkSpans ?? [])
                    return all.filter { NSIntersectionRange($0.sourceRange, probe).length > 0 }
                        .map { "\($0.kind)@\($0.sourceRange.location),\($0.sourceRange.length)" }
                        .joined(separator: " ")
                }
                return """
                \(style) chain seed \(seed) step \(step) (\(action)) diverged at \(divergence.index) near \(around.debugDescription)
                  live: \(divergence.live)
                  full: \(divergence.full)
                  live blocks there: \(blocks(live))
                  full blocks there: \(blocks(reference))
                  live spans there: \(spans(live))
                  full spans there: \(spans(reference))
                  live nested there: \(nested(live))
                  full nested there: \(nested(reference))
                  selection: \(live.textView.selectedRange())
                INITIAL: \(initial.debugDescription)
                DOC:
                \(current)
                """
            }
        }
        return nil
    }
}
