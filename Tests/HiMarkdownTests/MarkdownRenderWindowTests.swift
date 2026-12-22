import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The windows a partial render restyles are disjoint pieces, not one range from the old caret
/// to the new one: a far jump must leave the text between the two untouched, or its cost grows
/// with the distance (about 3 s across a 1 MB document).
@MainActor
final class MarkdownRenderWindowTests: XCTestCase {
    private let sentinel = NSAttributedString.Key("HiMarkdownRenderWindowTest")

    private func makeContainer() -> (MarkdownTextViewContainer, String) {
        let text = MarkdownWindowedRenderDifferentialTests.fixture
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(text)
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        return (container, text)
    }

    private func markMiddle(_ container: MarkdownTextViewContainer, in text: String) -> NSRange {
        let middle = (text as NSString).range(of: "Filler paragraph number 120 ")
        container.textView.textStorage?.addAttribute(
            sentinel,
            value: true,
            range: NSRange(location: middle.location, length: 1)
        )
        return middle
    }

    private func isMarked(_ container: MarkdownTextViewContainer, at location: Int) -> Bool {
        container.textView.textStorage?.attribute(sentinel, at: location, effectiveRange: nil) as? Bool == true
    }

    func testFarCaretJumpLeavesTheTextBetweenUntouched() {
        let (container, text) = makeContainer()
        let middle = markMiddle(container, in: text)

        container.textView.setSelectedRange(NSRange(location: (text as NSString).length - 5, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(
            isMarked(container, at: middle.location),
            "the jump restyled the text between the old and new caret"
        )
    }

    func testFirstEditAfterAFarJumpLeavesTheTextBetweenUntouched() {
        let (container, text) = makeContainer()
        let middle = markMiddle(container, in: text)
        let ns = text as NSString
        let spot = ns.range(of: "number 230 ").location + 4

        // The caret moved far away and the edit follows before any render ran.
        container.textView.setSelectedRange(NSRange(location: spot, length: 0))
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: spot, length: 0), with: "x")
        container.recordPendingSourceEdit(affectedRange: NSRange(location: spot, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(
            isMarked(container, at: middle.location),
            "the edit's render restyled the text between the old caret and the edit"
        )
        XCTAssertEqual(container.parseStatistics.fullParses, 1, "only the open should have parsed the whole document")
    }

    func testNearbyWindowsMergeAndFarWindowsStayApart() {
        let merged = MarkdownTextViewContainer.coalescedWindows(
            [
                NSRange(location: 5000, length: 100),
                NSRange(location: 0, length: 100),
                NSRange(location: 4000, length: 50)
            ],
            gap: 4096
        )
        XCTAssertEqual(merged, [NSRange(location: 0, length: 5100)])

        let apart = MarkdownTextViewContainer.coalescedWindows(
            [NSRange(location: 900_000, length: 80), NSRange(location: 100, length: 80)],
            gap: 4096
        )
        XCTAssertEqual(apart, [NSRange(location: 100, length: 80), NSRange(location: 900_000, length: 80)])
    }
}

/// A selection recorded by the previous render can lie beyond the end of a document that has since
/// shrunk (the caret was at the end, then text was deleted elsewhere before the next render ran).
extension MarkdownRenderWindowTests {
    func testAStalePreviousCaretBeyondTheShrunkenDocumentDoesNotTrap() {
        let (container, text) = makeContainer()
        let length = (text as NSString).length
        container.textView.setSelectedRange(NSRange(location: length, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        // The caret moves and a character is deleted before any render runs.
        let range = NSRange(location: 20, length: 1)
        container.textView.textStorage?.replaceCharacters(in: range, with: "")
        container.textView.setSelectedRange(NSRange(location: 20, length: 0))
        container.recordPendingSourceEdit(affectedRange: range)
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual((container.textView.string as NSString).length, length - 1)
    }

    func testClampingADisjointRangeYieldsAnEmptyRangeAtTheBoundary() {
        let container = NSRange(location: 0, length: 303)
        XCTAssertEqual(NSRange(location: 304, length: 0).clamped(to: container), NSRange(location: 303, length: 0))
        XCTAssertEqual(NSRange(location: 400, length: 10).clamped(to: container), NSRange(location: 303, length: 0))
        XCTAssertEqual(NSRange(location: 10, length: 20).clamped(to: container), NSRange(location: 10, length: 20))
        XCTAssertEqual(NSRange(location: 290, length: 40).clamped(to: container), NSRange(location: 290, length: 13))
        XCTAssertEqual(
            NSRange(location: 5, length: 3).clamped(to: NSRange(location: 20, length: 10)),
            NSRange(location: 20, length: 0)
        )
    }
}

/// Cases the windowed-render fuzz found: each leaves the storage styled differently from a fresh
/// full render until the fix.
extension MarkdownRenderWindowTests {
    private func assertMatchesFullRender(_ live: MarkdownTextViewContainer, _ message: String, line: UInt = #line) {
        let reference = MarkdownTextViewContainer()
        reference.frame = live.frame
        reference.updateText(live.textView.string)
        reference.textView.setSelectedRange(live.textView.selectedRange())
        reference.clearLastRenderedParseState()
        reference.applyMarkdownRendering(preservingSelection: true)
        guard let liveStorage = live.textView.textStorage, let fullStorage = reference.textView.textStorage else {
            return XCTFail("missing storage", line: line)
        }
        if let divergence = RenderFingerprint.firstDivergence(liveStorage, fullStorage) {
            XCTFail(
                "\(message): diverges at \(divergence.index)\n  live: \(divergence.live)\n  full: \(divergence.full)",
                line: line
            )
        }
    }

    private func edit(_ container: MarkdownTextViewContainer, replacing range: NSRange, with text: String, caret: Int) {
        container.textView.textStorage?.replaceCharacters(in: range, with: text)
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.recordPendingSourceEdit(affectedRange: range)
        container.applyMarkdownRendering(preservingSelection: true)
    }

    private func makeContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return container
    }

    func testReturnInTheMiddleOfAParagraphLineTightensItsFirstHalf() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 30)
        let source = filler + "A second line of ordinary prose, long enough that edits land in the middle of it.\n\nnext paragraph\n"
        let container = makeContainer(source)
        let split = (source as NSString).range(of: "A second line").location + 56

        edit(container, replacing: NSRange(location: split, length: 0), with: "\n", caret: split + 1)

        assertMatchesFullRender(container, "after splitting a paragraph line")
    }

    func testAPreviousCaretInsideABlockFollowsTheTextWhenAnEditShiftsIt() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 30)
        let source = filler + "before\n$$\n$$\nafter\n\n" + filler
        let container = makeContainer(source)
        let block = (source as NSString).range(of: "$$\n$$").location

        // The caret enters the block, then an edit above shifts the block by one character and the
        // caret leaves for that edit before the next render runs.
        container.textView.setSelectedRange(NSRange(location: block, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        edit(container, replacing: NSRange(location: 5, length: 0), with: "!", caret: 6)

        assertMatchesFullRender(container, "after an edit above shifted the block the caret had left")
    }

    func testDissolvingAMultiLineCodeSpanRestylesTheLinesItCovered() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 30)
        let source = filler + "> quote line\nTerm`\nmiddle line\nimage line here\nlast `code` here\n\n" + filler
        let container = makeContainer(source)
        let newline = (source as NSString).range(of: "> quote line\n").upperBound - 1

        // Removing the line break turns "Term`" into part of the quote, so its backtick no longer
        // pairs across the lines below it.
        edit(container, replacing: NSRange(location: newline, length: 1), with: "", caret: newline)

        assertMatchesFullRender(container, "after a deletion dissolved a code span spanning the lines below")
    }
}

extension MarkdownRenderWindowTests {
    func testAnEditThatTurnsTheNextLineIntoParagraphTextTightensTheLineAbove() {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 30)
        let source = filler + "first line\n[^1]: note\n\nrest of it\n"
        let container = makeContainer(source)
        let bracket = (source as NSString).range(of: "[^1]: note").location

        // "[^1]: note" stops being a footnote definition, so "first line" is no longer the last
        // line of its paragraph and drops its trailing gap.
        edit(container, replacing: NSRange(location: bracket, length: 1), with: "", caret: bracket)

        assertMatchesFullRender(container, "after the next line became paragraph text")
    }

    /// The first letter decides the direction of a whole paragraph or quote, so an edit in one line
    /// moves the others to the opposite side of the page.
    func testTheFirstLetterTurnsAllLinesOfItsText() {
        let hello = "\u{645}\u{631}\u{62D}\u{628}\u{627}"
        for prefix in ["", "> "] {
            let source = "\(prefix)12\n\(prefix)second line\n\(prefix)third line\n\nEnd\n"
            let container = makeContainer(source)
            let caret = prefix.count + 2
            edit(container, replacing: NSRange(location: caret, length: 0), with: hello, caret: caret + hello.count)
            assertMatchesFullRender(container, "a right-to-left word turned the text")
            edit(container, replacing: NSRange(location: caret, length: hello.count), with: "", caret: caret)
            assertMatchesFullRender(container, "without the word the text turned back")
        }
    }

    func testAnEmptyLineGivesTheLinesBelowTheirOwnDirection() {
        let source = "\u{645}\u{631}\u{62D}\u{628}\u{627}\nsecond line\nthird line\n\nEnd\n"
        let container = makeContainer(source)
        edit(container, replacing: NSRange(location: 5, length: 0), with: "\n", caret: 6)
        assertMatchesFullRender(container, "an empty line ends the text")
        edit(container, replacing: NSRange(location: 5, length: 1), with: "", caret: 5)
        assertMatchesFullRender(container, "the texts are one again")
    }
}
