import AppKit
import MarkdownCore
import XCTest
@testable import HiMarkdown

final class MarkdownFencedCodePasteTests: XCTestCase {
    @MainActor
    func testNativePasteKeepsTheFollowingParagraphOutsideTheCodeBlockAndUndoesInOneStep() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "Before.\n\n```python linenos\nprint(\"first\")\n\n```\n\nAFTER-CODE-MARKER."
        let pasted = "```\nCODE-SAMPLE-CONTINUATION"
        host.container.updateText(original)
        let insertion = (original as NSString).range(of: "\n\n```\n").location + 1
        let selection = NSRange(location: insertion, length: 0)
        view.setSelectedRange(selection)

        paste(pasted, into: view)
        let expected = "Before.\n\n````python linenos\nprint(\"first\")\n\(pasted)\n````\n\nAFTER-CODE-MARKER."
        XCTAssertEqual(view.string, expected)
        let caret = NSRange(location: insertion + 1 + pasted.utf16.count, length: 0)
        XCTAssertEqual(view.selectedRange(), caret)
        let parsed = MarkdownParser().parse(view.string)
        let code = try XCTUnwrap(parsed.blocks.first { $0.kind == .fencedCodeBlock(language: "python") })
        XCTAssertEqual((view.string as NSString).substring(with: code.contentRange), "print(\"first\")\n\(pasted)")
        XCTAssertFalse(NSLocationInRange(
            (view.string as NSString).range(of: "AFTER-CODE-MARKER.").location,
            code.sourceRange
        ))

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, original)
        XCTAssertEqual(view.selectedRange(), selection)
        undo.redo()
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), caret)
    }

    @MainActor
    func testPasteCanCompleteAFenceAcrossTheExistingLineAndPreservesCRLF() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "  ~~~swift info\r\n  ~~placeholder\r\n  ~~~~~~  \r\n\r\nNext."
        host.container.updateText(original)
        view.setSelectedRange((original as NSString).range(of: "placeholder"))

        paste("~~\nmore", into: view)
        XCTAssertEqual(view.string, "  ~~~~~swift info\r\n  ~~~~\r\nmore\r\n  ~~~~~~  \r\n\r\nNext.")
        XCTAssertEqual(view.selectedRange().location, (view.string as NSString).range(of: "more").upperBound)
    }

    @MainActor
    func testPlainPasteCanWidenAnUnclosedFenceWithoutAddingAClosingFence() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "```swift\nbody\n"
        host.container.updateText(original)
        view.setSelectedRange(NSRange(location: original.utf16.count, length: 0))
        let board = NSPasteboard.withUniqueName()
        board.setString("```", forType: .string)
        XCTAssertTrue(host.container.pastePlainText(from: board))
        board.releaseGlobally()

        XCTAssertEqual(view.string, "````swift\nbody\n```")
        let block = MarkdownParser().parse(view.string).blocks.first { $0.kind == .fencedCodeBlock(language: "swift") }
        XCTAssertNotNil(block)
        XCTAssertNil(block?.trailingMarkupRange)
    }

    @MainActor
    func testPasteLeavesUnambiguousFencesAndSourceModeSyntaxUntouched() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "```swift\nplaceholder\n```\n\nNext."
        for (sourceMode, pasted) in [(false, "~ ~\n~~~~~\n```swift\n    ```"), (true, "```\ncode")] {
            host.container.sourceCodeMode = sourceMode
            host.container.updateText(original)
            view.setSelectedRange((original as NSString).range(of: "placeholder"))
            paste(pasted, into: view)
            XCTAssertEqual(view.string, original.replacingOccurrences(of: "placeholder", with: pasted))
        }
    }

    @MainActor
    func testMultipleSelectionsWithinAndAcrossBlocksAreOneConsistentPaste() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "```a\nfirst\nsecond\n```\n\n~~~b\nthird\n~~~\n\nNext."
        host.container.updateText(original)
        let ranges = ["first", "second", "third"].map { NSValue(range: (original as NSString).range(of: $0)) }
        view.setSelectedRanges(ranges, affinity: .downstream, stillSelecting: false)
        XCTAssertEqual(view.selectedRanges, ranges)

        paste("```\n`````\n~~~~", into: view)
        let expected = "``````a\n```\n`````\n``````\n\n~~~~~b\n~~~~\n~~~~~\n\nNext."
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange().location, (expected as NSString).range(of: "\n~~~~\n").location + 5)
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, original)
        XCTAssertEqual(view.selectedRanges, ranges)
        undo.redo()
        XCTAssertEqual(view.string, expected)
    }

    @MainActor
    func testOnePasteCanRepairInlineFormattingAndACodeFence() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "**ab** and [cd](note.md)\n\n```python\nplaceholder\n```\n\nNext."
        host.container.updateText(original)
        let source = original as NSString
        let ranges = [source.range(of: "b** and [c"), source.range(of: "placeholder")].map(NSValue.init(range:))
        view.setSelectedRanges(ranges, affinity: .downstream, stillSelecting: false)

        paste("x\n```", into: view)

        XCTAssertEqual(view.string, "**a**x[d](note.md)\n\n````python\n```\n````\n\nNext.")
        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, original)
        XCTAssertEqual(view.selectedRanges, ranges)
    }

    @MainActor
    func testDisjointSelectionsOnOneLineCanCreateAClosingFenceTogether() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "```swift\nX`Y\n```\n\nNext."
        host.container.updateText(original)
        let ranges = ["X", "Y"].map { NSValue(range: (original as NSString).range(of: $0)) }
        view.setSelectedRanges(ranges, affinity: .downstream, stillSelecting: false)

        paste("`\n`", into: view)
        XCTAssertEqual(view.string, "````swift\n```\n````\n\nNext.")
    }

    @MainActor
    func testUnicodeLineSeparatorIsLiteralInTheSourceAndTheClipboard() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        for (body, pasted) in [
            ("\u{2028}body", "```"),
            ("body", "```\u{2028}literal")
        ] {
            let original = "```swift\n\(body)\n```\n\nNext."
            host.container.updateText(original)
            view.setSelectedRange((original as NSString).range(of: "body"))
            paste(pasted, into: view)
            XCTAssertEqual(view.string, original.replacingOccurrences(of: "body", with: pasted))
        }
    }

    @MainActor
    func testMultiSelectionThatIncludesTheClosingFenceAppliesTheExplicitReplacements() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let original = "```lang\nword\n```\n\nNext."
        host.container.updateText(original)
        let source = original as NSString
        let closer = source.range(of: "```", options: .backwards)
        let ranges = [source.range(of: "word"), closer].map(NSValue.init(range:))
        view.setSelectedRanges(ranges, affinity: .downstream, stillSelecting: false)

        paste("```\nreplacement", into: view)
        XCTAssertEqual(view.string, "```lang\n```\nreplacement\n\nNext.")
    }

    @MainActor
    func testPasteUsesLiveCodeBoundariesBeforeTheNextStyledRender() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.updateText("Old buffer.")
        let live = "```swift\nbody\n```\n\nNext."
        view.textStorage?.replaceCharacters(in: NSRange(location: 0, length: view.string.utf16.count), with: live)
        view.setSelectedRange((live as NSString).range(of: "body"))

        paste("```\nnew", into: view)
        XCTAssertEqual(view.string, "````swift\n```\nnew\n````\n\nNext.")
    }

    @MainActor
    func testMultilinePasteStaysInQuotedCodeAndCalloutCode() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        for prefix in ["", "> [!NOTE]\n> Keep this intro.\n"] {
            let original = prefix + "> ```swift\n> body\n> ```\n\nOutside."
            host.container.updateText(original)
            view.setSelectedRange(NSRange(location: (original as NSString).range(of: "body").upperBound, length: 0))

            paste("\n```\nnew code", into: view)

            let expected = prefix + "> ````swift\n> body\n> ```\n> new code\n> ````\n\nOutside."
            XCTAssertEqual(view.string, expected)
            XCTAssertEqual(view.selectedRange().location, (expected as NSString).range(of: "new code").upperBound)
            let undo = try XCTUnwrap(view.undoManager)
            undo.undo()
            XCTAssertEqual(view.string, original)
        }
    }

    @MainActor
    func testURLPastedOverLiteralCodeDoesNotBecomeAMarkdownLink() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        for prefix in ["", "> "] {
            let original = "\(prefix)```text\n\(prefix)word\n\(prefix)```\n\nAfter."
            host.container.updateText(original)
            view.setSelectedRange((original as NSString).range(of: "word"))

            paste("https://example.com", into: view)

            XCTAssertEqual(view.string, original.replacingOccurrences(of: "word", with: "https://example.com"))
        }
    }

    @MainActor
    private func paste(_ text: String, into view: MarkdownTextView) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        XCTAssertTrue(view.pasteMarkdown(from: board))
    }
}
