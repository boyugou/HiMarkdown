import AppKit
import MarkdownCore
import XCTest
@testable import HiMarkdown

final class MarkdownInlineCodeEditingTests: XCTestCase {
    @MainActor
    func testProseFormattingDoesNotInsertMarkdownAcrossAnInlineCodeBoundary() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let source = "Use ``alpha ` beta``. After."
        let view = container.textView
        container.updateText(source)
        let codeSelection = (source as NSString).range(of: "alpha")
        view.setSelectedRange(codeSelection)

        container.applyStrongStyle()
        container.applyEmphasisStyle()
        container.applyUnderlineStyle()
        container.applyStrikethroughStyle()
        container.applyHighlightStyle()
        container.applyInlineMathStyle()
        container.applyLinkStyle()
        container.applyWikilinkStyle()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), codeSelection)
        XCTAssertFalse(view.undoManager?.canUndo == true)

        view.setSelectedRange(NSRange(location: codeSelection.location - 1, length: 0))
        container.applyStrongStyle()
        XCTAssertEqual(view.string, source)

        view.setSelectedRange((source as NSString).range(of: "Use ``alpha"))
        container.applyStrongStyle()
        XCTAssertEqual(view.string, source)

        view.setSelectedRange((source as NSString).range(of: "Use ``alpha ` beta``"))
        container.applyStrongStyle()
        XCTAssertEqual(view.string, "**Use ``alpha ` beta``**. After.")
    }

    @MainActor
    func testPastingConflictingBackticksKeepsCodeAndCaretAndUndoesAtomically() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Code span: ``alpha ` beta``. After code."
        let selection = (source as NSString).range(of: "beta")
        host.container.updateText(source)
        view.setSelectedRange(selection)

        paste("b `` eta", into: view)
        let expected = "Code span: ```alpha ` b `` eta```. After code."
        XCTAssertEqual(view.string, expected)
        try assertInlineCode(["alpha ` b `` eta"], in: view.string)
        let caret = NSRange(location: (expected as NSString).range(of: "eta").upperBound, length: 0)
        XCTAssertEqual(view.selectedRange(), caret)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRange(), selection)
        undo.redo()
        XCTAssertEqual(view.string, expected)
        XCTAssertEqual(view.selectedRange(), caret)
    }

    @MainActor
    func testPastingBackticksAtAnEdgeAddsPaddingAndPreservesLiteralSpaces() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Use `word` here."
        for literal in ["`tail", "head`", "  padded  ", "`", "   "] {
            host.container.updateText(source)
            view.setSelectedRange((source as NSString).range(of: "word"))
            paste(literal, into: view)
            try assertInlineCode([literal], in: view.string)
            XCTAssertTrue(view.string.hasSuffix(" here."))
            let code = try XCTUnwrap(MarkdownParser().parse(view.string).spans.first { $0.kind == .code })
            XCTAssertEqual(view.selectedRange(), NSRange(location: NSMaxRange(code.contentRange), length: 0))
        }
    }

    @MainActor
    func testPastedURLsReplaceCodeContentsLiterally() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Use `example` here."
        for url in ["https://example.com", "https://example.com/image.png"] {
            host.container.updateText(source)
            view.setSelectedRange((source as NSString).range(of: "example"))
            paste(url, into: view)
            XCTAssertEqual(view.string, "Use `\(url)` here.")
            try assertInlineCode([url], in: view.string)
        }
    }

    @MainActor
    func testTypingABacktickWithinCodePreservesTheSpan() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        for (source, offset, literal, expected) in [
            ("Use `word` here.", 0, "`word", "Use `` `word `` here."),
            ("Use ` word ` here.", 4, "word`", "Use `` word` `` here."),
            ("Use ``word`` here.", 2, "wo`rd", "Use ``wo`rd`` here.")
        ] {
            host.container.updateText(source)
            let word = (source as NSString).range(of: "word")
            let caret = NSRange(location: word.location + offset, length: 0)
            view.setSelectedRange(caret)
            view.insertText("`", replacementRange: caret)
            try assertInlineCode([literal], in: view.string)
            XCTAssertEqual(view.string, expected)
        }
    }

    @MainActor
    func testCodeCommandUnwrapsAMultibacktickSpanWithoutChangingItsContents() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Use `` word `` here."
        host.container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "word"))
        host.container.applyCodeStyle()
        XCTAssertEqual(view.string, "Use word here.")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 4, length: 4))
    }

    @MainActor
    func testSingleSoftBreakCanStayInsideARepairedCodeSpan() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Use ``word`` here."
        host.container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "word"))
        paste("x `` y\nz", into: view)
        XCTAssertEqual(view.string, "Use ```x `` y\nz``` here.")
        try assertInlineCode(["x `` y\nz"], in: view.string)
    }

    @MainActor
    func testNearbyBacktickRunFormedByTheSamePasteCannotStealTheOpener() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Lead `x, then ``word`` tail."
        host.container.updateText(source)
        let ranges = ["x", "word"].map { NSValue(range: (source as NSString).range(of: $0)) }
        view.setSelectedRanges(ranges, affinity: .downstream, stillSelecting: false)
        paste("``\nx `` y", into: view)
        XCTAssertEqual(view.string, "Lead ```, then ````x `` y```` tail.")
        try assertInlineCode(["x `` y"], in: view.string)
    }

    @MainActor
    func testRawSourceModeKeepsDirectMarkdownEdits() {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let source = "Use ``word`` here."
        host.container.sourceCodeMode = true
        host.container.updateText(source)
        view.setSelectedRange((source as NSString).range(of: "word"))
        paste("x `` y", into: view)
        XCTAssertEqual(view.string, "Use ``x `` y`` here.")
    }

    @MainActor
    private func paste(_ text: String, into view: MarkdownTextView) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        XCTAssertTrue(view.pasteMarkdown(from: board))
    }

    private func assertInlineCode(_ content: [String], in source: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let parsed = MarkdownParser().parse(source)
        let actual = parsed.spans.filter { $0.kind == .code }
            .map { (source as NSString).substring(with: $0.contentRange) }
        XCTAssertEqual(actual, content, file: file, line: line)
    }
}
