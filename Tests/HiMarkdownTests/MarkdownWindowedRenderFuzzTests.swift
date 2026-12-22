import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Random caret moves and edits on documents built from the constructs that reveal or conceal
/// as a whole. After every step the live container, which renders only the windows that
/// changed, must be styled exactly like a fresh full render of the same text and selection.
///
/// Deep mining needs no source edits:
///   HIMARKDOWN_RENDER_CHAIN_COUNT=2000 HIMARKDOWN_RENDER_CHAIN_STEPS=20 \
///     swift test --filter MarkdownWindowedRenderFuzzTests
/// HIMARKDOWN_RENDER_CHAIN_FIRST=<n> starts at another chain, so several processes can share
/// the work. A failure prints its chain seed; replay just that chain with
/// HIMARKDOWN_RENDER_CHAIN_SEED=<seed>.
@MainActor
final class MarkdownWindowedRenderFuzzTests: XCTestCase {
    private static let fragments = [
        "# Heading", "===", "---", "Plain paragraph with enough words to give the line some length.",
        "A second line of ordinary prose, long enough that edits land in the middle of it.",
        "**bold", "bold** after", "text with *emphasis* and `code` and a [link](https://x.example)",
        "![image](a.png)", "[![badge](i.png)](https://x.example)", "inline $x^2$ math here",
        "- item", "- [ ] task", "1. one", "> quote line", "> [!NOTE]", "> alert body line",
        "> | a | b |", "> | --- | --- |", "> | 1 | 2 |",
        "| A | B |", "|---|---|", "| 1 | 2 |",
        "```swift", "let value = 1", "```", "$$", "x = 1", "$$",
        "<!-- comment -->", "    indented line", "Term", ": definition", "[^1]: note", "text[^1] here", "",
        // Text outside ASCII: CJK, surrogate pairs, a ZWJ sequence, and a combining mark all
        // change the UTF-16 length of what a delimiter or offset is measured against.
        "\u{4F60}\u{597D}\u{FF0C}\u{4E16}\u{754C}\u{3002}\u{8FD9}\u{662F}\u{4E00}\u{4E2A}\u{6BB5}\u{843D}",
        "**\u{52A0}\u{7C97}**\u{6587}\u{672C}\u{548C}`\u{4EE3}\u{7801}`",
        "emoji \u{1F600} in a line \u{1F44D}", "family \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} here",
        "cafe\u{301} au lait",
        "> \u{5F15}\u{7528}\u{884C}", "- \u{5217}\u{8868}\u{9879}", "| \u{4F60} | \u{597D} |"
    ]
    private static let typed = ["x", " ", "*", "`", "$", "_", "|", "-", "#", ">", "\n", "[", "]", "(", ")", "!", "=",
                                "\u{4F60}", "\u{1F600}", "\u{301}"]

    func testRandomChainsMatchFullRenders() {
        let env = ProcessInfo.processInfo.environment
        let steps = env["HIMARKDOWN_RENDER_CHAIN_STEPS"].flatMap(Int.init) ?? 12
        if let text = env["HIMARKDOWN_RENDER_CHAIN_SEED"], let seed = UInt64(text) {
            if let failure = runChain(seed: seed, steps: steps) { XCTFail(failure) }
            return
        }
        let count = env["HIMARKDOWN_RENDER_CHAIN_COUNT"].flatMap(Int.init) ?? 6
        let first = env["HIMARKDOWN_RENDER_CHAIN_FIRST"].flatMap(Int.init) ?? 0
        for index in first..<(first + count) {
            let seed = 0xA11CE &+ UInt64(index) &* 0x9E37_79B9_7F4A_7C15
            if let failure = runChain(seed: seed, steps: steps) {
                XCTFail(failure)
                return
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
    private func runChain(seed: UInt64, steps: Int) -> String? {
        var state = seed
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 11
        }
        func pick(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }

        var lines: [String] = []
        for _ in 0..<(24 + pick(20)) { lines.append(Self.fragments[pick(Self.fragments.count)]) }
        let initial = lines.joined(separator: "\n") + "\n"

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
            let text = live.textView.string as NSString
            func boundary(_ location: Int) -> Int {
                location >= text.length ? text.length : text.rangeOfComposedCharacterSequence(at: location).location
            }
            let action: String
            switch pick(12) {
            case 0...3:
                let location = boundary(pick(text.length + 1))
                let length = pick(4) == 0
                    ? boundary(location + pick(min(40, text.length - location) + 1)) - location
                    : 0
                live.textView.setSelectedRange(NSRange(location: location, length: length))
                action = "select \(location),\(length)"
            case 4...7:
                let location = boundary(pick(text.length + 1))
                var inserted = Self.typed[pick(Self.typed.count)]
                // AppKit extends the font of a combining mark to the line ending before it,
                // so give a mark at the start of a line a letter to combine with.
                if inserted == "\u{301}", location == 0 || text.character(at: location - 1) == 0x0A {
                    inserted = "e\u{301}"
                }
                let range = NSRange(location: location, length: 0)
                type(inserted, replacing: range)
                action = "insert \(inserted.debugDescription) at \(location)"
            case 8, 9:
                // Typing over a selection: the replaced range is not empty.
                guard text.length > 1 else { continue }
                let location = boundary(pick(text.length - 1))
                let end = boundary(min(text.length, location + 1 + pick(min(24, text.length - location))))
                let range = NSRange(location: location, length: max(1, end - location))
                let replacement = pick(3) == 0 ? "" : Self.typed[pick(Self.typed.count)]
                type(replacement, replacing: range)
                action = "replace \(range.length) at \(location) with \(replacement.debugDescription)"
            default:
                guard text.length > 0 else { continue }
                let range = text.rangeOfComposedCharacterSequence(at: pick(text.length))
                let deleted = text.substring(with: range)
                type("", replacing: range)
                action = "delete \(deleted.debugDescription) at \(range.location)"
            }
            if ProcessInfo.processInfo.environment["HIMARKDOWN_RENDER_CHAIN_TRACE"] == "1" {
                FileHandle.standardError
                    .write(
                        Data(
                            "FUZZTRACE seed \(seed) step \(step): \(action), length \((live.textView.string as NSString).length), selection \(live.textView.selectedRange())\n"
                                .utf8
                        )
                    )
            }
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
                chain seed \(seed) step \(step) (\(action)) diverged at \(divergence.index) near \(around.debugDescription)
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
