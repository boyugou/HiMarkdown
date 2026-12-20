import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Differential check of the incremental derived-state splice. After every
/// edit in a wide sweep, the four per-render derived-state passes an incremental
/// commit splices (math/fenced/table block ranges, the spell-check code
/// exclusion index, the math hit-test index, and the multi-line-span scan) must
/// match a fresh container that loaded the post-edit text and recomputed them
/// whole. The container decides on its own whether an edit splices or full-
/// reparses; either way its derived state must equal the full recompute, so the
/// assertions hold unconditionally and a `derivedStateSpliceCount` guard proves
/// the sweep actually exercises the splice path.
final class MarkdownDerivedStateDifferentialTests: XCTestCase {
    /// Rich fixture exercising every pass: fenced code, a pipe table, block and
    /// inline math, emphasis/links, and reference definitions.
    private let richDocument = """
    # Title here

    A paragraph with **bold**, *italic*, `code`, and a [link](https://example.com).

    - first item
    - second item with *emphasis*

    > A quote with **strong** text.

    ```swift
    let x = 1
    print(x)
    ```

    | Col A | Col B |
    |-------|-------|
    | a1    | b1    |
    | a2    | b2    |

    Inline math $x^2 + y^2$ in a sentence.

    $$
    a = b + c
    $$

    A reference [rlink][rd] usage line.

    [rd]: https://ref.example.com

    Final paragraph with more `inline code` and $z_0$ math.
    """

    /// Math-heavy: several inline spans and two blocks, to stress the math
    /// hit-test region splice specifically.
    private let mathDocument = """
    Intro prose with no math.

    First $a+1$ and second $b-2$ inline.

    $$
    \\sum_i x_i
    $$

    Between blocks prose here.

    More $c \\cdot d$ inline math.

    $$
    z = 0
    $$

    Trailing prose paragraph.
    """

    /// Code-heavy: multiple fenced blocks and inline code, to stress the
    /// exclusion cover and fenced-range splice.
    private let codeDocument = """
    Prose one with `inline`.

    ```python
    def f():
        return 1
    ```

    Prose two paragraph here.

    ```
    plain fence
    ```

    Prose three with `more code` inline.

    Indented code:

        indented block
        second line

    Final prose.
    """

    @MainActor
    func testSweptEditsMatchFullRecompute() {
        var totalSplices = 0
        let editor = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let oracle = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))

        // Position sweeps: each edit is applied from a clean reload of the base,
        // so every boundary (a fence edge, a table row, a math delimiter, a
        // reference definition) is hit in turn. Strides keep the run bounded.
        totalSplices += sweepInsertions(
            in: richDocument, chars: ["x", "*", "`", "$"], stride: 3,
            editor: editor, oracle: oracle
        )
        for document in [mathDocument, codeDocument] {
            totalSplices += sweepInsertions(
                in: document, chars: ["x", "$", "`"], stride: 4,
                editor: editor, oracle: oracle
            )
        }
        totalSplices += sweepDeletions(in: richDocument, stride: 3, editor: editor, oracle: oracle)
        totalSplices += sweepReplacements(in: richDocument, stride: 6, editor: editor, oracle: oracle)

        XCTAssertGreaterThan(
            totalSplices, 150,
            "expected many edits to exercise the derived-state splice path, not silently full-recompute"
        )
    }

    /// Accumulation stress: the container feeds each render's spliced derived
    /// state forward as the next edit's prior, so a drift can compound across
    /// keystrokes even when each single step looked fine. A deterministic chain
    /// of edits must stay equal to a full recompute at every step.
    @MainActor
    func testSequentialEditChainMatchesFullRecompute() {
        let editor = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let oracle = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        // A large, mostly-prose document: it renders fast (no math blocks to
        // rasterize) and its wide paragraph interiors mean interior edits clear
        // the parser's `safeRange + 32 < length` splice guard, so the chain
        // actually exercises the incremental path it exists to stress. A code
        // fence, a table, and inline spans keep every pass represented.
        var chainLines: [String] = []
        for index in 1...30 {
            chainLines.append("## Section \(index)")
            chainLines.append("")
            // Long plain-prose paragraph so most interior positions splice; a few
            // sections carry inline markup / a fence / a table to keep every pass
            // represented without saturating the doc in delimiters.
            chainLines.append(
                "This is an ordinary prose paragraph number \(index) with several plain "
                    + "words that stretch across the line so an interior edit stays well inside a single "
                    + "paragraph and away from any structural delimiter run in section \(index) here."
            )
            chainLines.append("")
            if index % 6 == 0 {
                chainLines.append(
                    "It also has **bold \(index)** and `code\(index)` and a "
                        + "[link\(index)](https://example.com/\(index)) inline span in the prose."
                )
                chainLines.append("")
            }
            if index == 8 {
                chainLines.append("```swift\nlet value = \(index)\nprint(value)\n```")
                chainLines.append("")
            }
            if index == 16 {
                chainLines.append("| Col A | Col B |\n|-------|-------|\n| a\(index) | b\(index) |")
                chainLines.append("")
            }
        }
        let chainBase = chainLines.joined(separator: "\n")
        editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.updateText(chainBase)

        var state: UInt64 = 0xD3F1
        func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
        func pick(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }

        var source = chainBase
        var splices = 0
        for step in 0..<180 {
            let ns = source as NSString
            let deleting = ns.length > 40 && pick(4) == 0
            let editRange: NSRange
            let replacement: String
            if deleting {
                editRange = NSRange(location: pick(ns.length), length: 1)
                replacement = ""
            } else {
                // Plain characters: the swept test already covers structural
                // inserts; the chain's job is to stress the splice path itself
                // accumulating across many keystrokes.
                editRange = NSRange(location: pick(ns.length + 1), length: 0)
                replacement = ["x", "y", "z", " ", "e", "t", "a", "o"][pick(8)]
            }
            let post = ns.replacingCharacters(in: editRange, with: replacement)

            let before = editor.derivedStateSpliceCount
            editor.clearRenderInvalidationState()
            editor.textView.textStorage?.replaceCharacters(in: editRange, with: replacement)
            let caret = min(editRange.location + (replacement as NSString).length, (post as NSString).length)
            editor.textView.setSelectedRange(NSRange(location: caret, length: 0))
            editor.recordPendingSourceEdit(affectedRange: editRange)
            editor.applyMarkdownRendering(preservingSelection: true)

            oracle.textView.setSelectedRange(NSRange(location: 0, length: 0))
            oracle.updateText(post)

            assertDerivedStateEqual(editor: editor, oracle: oracle, post: post, label: "chain step \(step)")
            if editor.derivedStateSpliceCount > before { splices += 1 }
            source = post // feed forward, as the container does
        }
        XCTAssertGreaterThan(splices, 60, "expected the chain to exercise the splice path")
    }

    /// The boolean-flag trap the count/range-list conversion guards: a document
    /// whose only math is one block, edited so the block is removed, must report
    /// no math afterward — a naive "shift the suffix positions" splice cannot
    /// flip a document-wide boolean.
    @MainActor
    func testRemovingOnlyMathBlockClearsContainsMathBlock() {
        let source = """
        Lots of prose up top with no math at all, several lines of it.

        More ordinary paragraphs to keep the edit far from the block.

        $$
        e = mc^2
        $$

        Trailing prose paragraph well below the block.
        """
        let editor = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        editor.updateText(source)
        editor.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(editor.lastRenderedContainsMathBlock)

        // Delete the whole `$$ … $$` block including its surrounding blank lines.
        let ns = source as NSString
        let blockStart = ns.range(of: "$$").location
        let closingRange = ns.range(of: "$$", options: [.backwards])
        let blockEnd = NSMaxRange(closingRange)
        let deleteRange = NSRange(location: blockStart, length: blockEnd - blockStart)

        editor.clearRenderInvalidationState()
        editor.textView.textStorage?.replaceCharacters(in: deleteRange, with: "")
        editor.textView.setSelectedRange(NSRange(location: blockStart, length: 0))
        editor.recordPendingSourceEdit(affectedRange: deleteRange)
        editor.applyMarkdownRendering(preservingSelection: true)

        XCTAssertFalse(
            editor.lastRenderedContainsMathBlock,
            "removing the document's only math block must clear the contains-math flag"
        )
        XCTAssertEqual(editor.lastRenderedMathBlockRanges, [])
        XCTAssertEqual(editor.lastRenderedMathRegionRanges, [])
        // The math hit-test index must agree at every location.
        let editedLength = (editor.textView.string as NSString).length
        for location in 0...editedLength {
            XCTAssertFalse(editor.locationIsInMath(location))
        }
    }

    // MARK: - Sweep helpers

    @MainActor
    private func sweepInsertions(
        in base: String, chars: [String], stride strideBy: Int,
        editor: MarkdownTextViewContainer, oracle: MarkdownTextViewContainer
    ) -> Int {
        let ns = base as NSString
        var splices = 0
        for location in Swift.stride(from: 0, through: ns.length, by: strideBy) {
            for insert in chars {
                let post = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: insert)
                splices += applyAndCompare(
                    base: base, editRange: NSRange(location: location, length: 0),
                    replacement: insert, post: post, editor: editor, oracle: oracle,
                    label: "insert \(escaped(insert)) at \(location)"
                )
            }
        }
        return splices
    }

    @MainActor
    private func sweepDeletions(
        in base: String, stride strideBy: Int,
        editor: MarkdownTextViewContainer, oracle: MarkdownTextViewContainer
    ) -> Int {
        let ns = base as NSString
        var splices = 0
        for location in Swift.stride(from: 0, to: ns.length, by: strideBy) {
            let range = NSRange(location: location, length: 1)
            let post = ns.replacingCharacters(in: range, with: "")
            splices += applyAndCompare(
                base: base, editRange: range, replacement: "", post: post,
                editor: editor, oracle: oracle, label: "delete at \(location)"
            )
        }
        return splices
    }

    @MainActor
    private func sweepReplacements(
        in base: String, stride strideBy: Int,
        editor: MarkdownTextViewContainer, oracle: MarkdownTextViewContainer
    ) -> Int {
        let ns = base as NSString
        var splices = 0
        for location in Swift.stride(from: 0, to: max(0, ns.length - 4), by: strideBy) {
            for replacement in ["z", "word"] {
                let range = NSRange(location: location, length: 3)
                let post = ns.replacingCharacters(in: range, with: replacement)
                splices += applyAndCompare(
                    base: base, editRange: range, replacement: replacement, post: post,
                    editor: editor, oracle: oracle, label: "replace \(range) with \(escaped(replacement))"
                )
            }
        }
        return splices
    }

    /// Resets `editor` to `base`, applies one edit through the incremental
    /// commit path, loads `post` fresh into `oracle`, and asserts every derived
    /// range list and index matches. Returns 1 if the edit spliced, else 0.
    @MainActor
    private func applyAndCompare(
        base: String, editRange: NSRange, replacement: String, post: String,
        editor: MarkdownTextViewContainer, oracle: MarkdownTextViewContainer, label: String
    ) -> Int {
        // Reset the caret to the document start before each reload: reusing a
        // container as the text shrinks would otherwise leave a stale, now
        // out-of-bounds selection that the render's paragraph probe rejects.
        editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
        editor.updateText(base)
        let splicesBefore = editor.derivedStateSpliceCount

        editor.clearRenderInvalidationState()
        editor.textView.textStorage?.replaceCharacters(in: editRange, with: replacement)
        let caret = min(editRange.location + (replacement as NSString).length, (post as NSString).length)
        editor.textView.setSelectedRange(NSRange(location: caret, length: 0))
        editor.recordPendingSourceEdit(affectedRange: editRange)
        editor.applyMarkdownRendering(preservingSelection: true)

        oracle.textView.setSelectedRange(NSRange(location: 0, length: 0))
        oracle.updateText(post)

        assertDerivedStateEqual(editor: editor, oracle: oracle, post: post, label: label)
        return editor.derivedStateSpliceCount > splicesBefore ? 1 : 0
    }

    @MainActor
    private func assertDerivedStateEqual(
        editor: MarkdownTextViewContainer, oracle: MarkdownTextViewContainer,
        post: String, label: String
    ) {
        XCTAssertEqual(
            editor.lastRenderedContainsMathBlock,
            oracle.lastRenderedContainsMathBlock,
            "containsMathBlock mismatch \(label)"
        )
        XCTAssertEqual(
            editor.lastRenderedContainsFencedCodeBlock,
            oracle.lastRenderedContainsFencedCodeBlock,
            "containsFencedCodeBlock mismatch \(label)"
        )
        assertRanges(editor.lastRenderedMathBlockRanges, oracle.lastRenderedMathBlockRanges, "math blocks", label)
        assertRanges(
            editor.lastRenderedFencedCodeBlockRanges,
            oracle.lastRenderedFencedCodeBlockRanges,
            "fenced",
            label
        )
        assertRanges(editor.lastRenderedTableBlockRanges, oracle.lastRenderedTableBlockRanges, "table", label)
        assertRanges(editor.lastRenderedCodeExclusionRanges, oracle.lastRenderedCodeExclusionRanges, "exclusion", label)
        assertRanges(editor.lastRenderedMathRegionRanges, oracle.lastRenderedMathRegionRanges, "math region", label)
        assertRanges(
            editor.lastRenderedMultiLineSpanRanges,
            oracle.lastRenderedMultiLineSpanRanges,
            "multi-line",
            label
        )

        // Index surfaces the consumers actually query.
        let length = (post as NSString).length
        for location in 0...length {
            XCTAssertEqual(
                editor.locationIsInMath(location), oracle.locationIsInMath(location),
                "math-index mismatch at \(location) \(label)"
            )
            XCTAssertEqual(
                editor.spellCheckLayoutDelegate.exclusionIndex?.contains(location: location) ?? false,
                oracle.spellCheckLayoutDelegate.exclusionIndex?.contains(location: location) ?? false,
                "exclusion-index mismatch at \(location) \(label)"
            )
        }
    }

    private func assertRanges(_ lhs: [NSRange]?, _ rhs: [NSRange]?, _ pass: String, _ label: String) {
        XCTAssertEqual(normalize(lhs), normalize(rhs), "\(pass) ranges mismatch \(label)")
    }

    private func normalize(_ ranges: [NSRange]?) -> [[Int]] {
        (ranges ?? [])
            .map { [$0.location, $0.length] }
            .sorted { $0[0] != $1[0] ? $0[0] < $1[0] : $0[1] < $1[1] }
    }

    private func escaped(_ s: String) -> String {
        s.isEmpty ? "''" : (s == " " ? "'space'" : "'\(s)'")
    }
}
