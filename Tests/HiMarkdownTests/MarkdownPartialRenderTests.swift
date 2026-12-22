import MarkdownCore
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An edit or a caret move styles only part of the document. The result must look like the
/// same document opened again.
@MainActor
final class MarkdownPartialRenderTests: XCTestCase {
    func testMovingTheCaretKeepsTheStyleOfABlockInsideAnother() throws {
        // The comment is a block of its own inside the callout. Whichever is styled last wins.
        // The lines are long enough that the old and the new caret are styled apart.
        let source = """
        > [!NOTE]
        <!-- comment -->
        > | --- | --- |
        A second line of ordinary prose, long enough that edits land in the middle of it.
        Plain paragraph with enough words to give the line some length.

        """
        try assertMatchesFreshRender(source) { textView in
            let caret = (source as NSString).range(of: "edits land").location + 2
            textView.setSelectedRange(NSRange(location: caret, length: 0))
        }
    }

    func testReplacingADelimiterStylesEverythingItEnclosed() throws {
        let formula = "Intro line\n$$\nx = 1\n$$\nMiddle **bold** line\n$$\ny = 2\n$$\nLast line\n"
        let code = "Intro line\n```\nlet x = 1\n```\nMiddle **bold** line\n```\nlet y = 2\n```\nLast line\n"
        for (source, delimiter) in [(formula, "$$"), (code, "```")] {
            for typed in ["]", ""] {
                try assertMatchesFreshRender(source) { textView in
                    let opening = (source as NSString).range(of: delimiter)
                    let range = NSRange(location: opening.location - 3, length: opening.length + 3)
                    textView.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
                    textView.insertText(typed, replacementRange: range)
                }
            }
        }
    }

    /// The parser lists blocks and spans in the order it finds them. The look of a document
    /// depends only on where they are, in a full render and in every partial one.
    func testTheOrderOfParsedBlocksAndSpansDoesNotChangeTheResult() {
        let source = """
        > [!NOTE]
        <!-- comment -->
        > text w*ith *em*phasis* and `code`

        | A | **B** |
        |---|---|
        | 1 | [2](https://x.example) |

        ***[Linked *words*](https://x.example)*** [![badge](i.png)](https://x.example) $x^2$

        """
        let renderer = MarkdownAttributeRenderer()
        let parsed = renderer.parse(source)
        let reversed = ParsedMarkdown(source: source, blocks: parsed.blocks.reversed(), spans: parsed.spans.reversed())
        let lines = parsed.blocks.map { (source as NSString).lineRange(for: $0.sourceRange) }

        for range in [nil] + lines.map(Optional.some) {
            let expected = renderer.render(document: parsed, width: 700, restrictedTo: range)
            let result = renderer.render(document: reversed, width: 700, restrictedTo: range)
            let divergence = RenderFingerprint.firstDivergence(result, expected)
            XCTAssertNil(divergence, "\(String(describing: range)): \(String(describing: divergence))")
            XCTAssertEqual(
                MarkdownSpellCheckExclusion.ranges(in: reversed, restrictedTo: range),
                MarkdownSpellCheckExclusion.ranges(in: parsed, restrictedTo: range)
            )
        }
    }

    private func assertMatchesFreshRender(_ source: String, after change: (MarkdownTextView) -> Void) throws {
        let live = MarkdownTextViewContainer()
        live.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        live.textView.delegate = coordinator
        live.updateText(source)
        live.applyMarkdownRendering(preservingSelection: true)
        withExtendedLifetime(coordinator) { change(live.textView) }
        live.applyMarkdownRendering(preservingSelection: true)

        let fresh = MarkdownTextViewContainer()
        fresh.frame = live.frame
        fresh.updateText(live.textView.string)
        fresh.textView.setSelectedRange(live.textView.selectedRange())
        fresh.clearLastRenderedParseState()
        fresh.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(fresh.textView.selectedRange(), live.textView.selectedRange())

        let divergence = RenderFingerprint.firstDivergence(
            try XCTUnwrap(live.textView.textStorage), try XCTUnwrap(fresh.textView.textStorage)
        )
        XCTAssertNil(divergence, "\(live.textView.string.debugDescription): \(String(describing: divergence))")
    }
}
