import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A partial render (the windowed path every caret move and keystroke takes) must leave the
/// text storage exactly as a fresh full render at the same text and selection would. The
/// fixture holds every construct that reveals or conceals as a whole (a fence, display math,
/// a table, a quoted table, an alert, multi-line emphasis, a badge), separated by enough prose
/// that far jumps between them are real, and the probes jump, edit, and leave each construct.
@MainActor
final class MarkdownWindowedRenderDifferentialTests: XCTestCase {
    private static func prose(_ count: Int, from start: Int) -> String {
        (start..<(start + count))
            .map { "Filler paragraph number \($0) with plain words to give the document length.\n" }
            .joined(separator: "\n")
    }

    static let fixture: String = [
        "# Title\n",
        prose(25, from: 1),
        "```swift\nlet value = 1\nprint(value)\n```\n",
        prose(25, from: 26),
        "$$\nx^2 + y^2 = z^2\n$$\n",
        prose(25, from: 51),
        "| Name | Value |\n| --- | --- |\n| one | 1 |\n| two | 2 |\n",
        prose(25, from: 76),
        "> | k | v |\n> | --- | --- |\n> | quoted | 1 |\n> | rows | 2 |\n",
        prose(25, from: 101),
        "> [!NOTE]\n> First alert line.\n> Second alert line.\n",
        prose(25, from: 126),
        "This paragraph has **bold text that\ncontinues on the next line** and ends here.\n",
        prose(25, from: 151),
        "[![Build](badge.png)](https://example.com/build) trailing words\n",
        prose(25, from: 176),
        "- item one\n- [ ] task item\n- item three\n\n1. first\n2. second\n",
        prose(25, from: 201),
        "> A plain quote line.\n> Another quote line.\n",
        prose(10, from: 226)
    ].joined(separator: "\n")

    private func makeContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return container
    }

    private func moveCaret(_ container: MarkdownTextViewContainer, to location: Int) {
        container.textView.setSelectedRange(NSRange(location: location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
    }

    private func type(_ container: MarkdownTextViewContainer, replacing range: NSRange, with text: String) {
        container.textView.textStorage?.replaceCharacters(in: range, with: text)
        container.textView.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
        container.recordPendingSourceEdit(affectedRange: range)
        container.applyMarkdownRendering(preservingSelection: true)
    }

    /// A fresh full render of the live container's text at its current selection.
    private func assertMatchesFullRender(
        _ live: MarkdownTextViewContainer, reference: MarkdownTextViewContainer, step: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let text = live.textView.string
        reference.updateText(text)
        reference.textView.setSelectedRange(live.textView.selectedRange())
        reference.clearLastRenderedParseState()
        reference.applyMarkdownRendering(preservingSelection: true)

        guard let a = live.textView.textStorage, let b = reference.textView.textStorage else {
            return XCTFail("missing storage", file: file, line: line)
        }
        XCTAssertEqual(a.string, b.string, file: file, line: line)
        if let divergence = RenderFingerprint.firstDivergence(a, b) {
            let around = (text as NSString).substring(with: NSRange(
                location: max(0, divergence.index - 20),
                length: min(60, a.length - max(0, divergence.index - 20))
            ))
            XCTFail(
                "after \(step): attributes diverge at \(divergence.index) near \(around.debugDescription)\n  live: \(divergence.live)\n  full: \(divergence.full)",
                file: file,
                line: line
            )
        }
    }

    private func location(of marker: String, in text: String, offset: Int = 0) -> Int {
        let found = (text as NSString).range(of: marker)
        precondition(found.location != NSNotFound, "fixture is missing \(marker)")
        return found.location + offset
    }

    func testCaretJumpsAcrossTheDocumentMatchFullRenders() {
        let text = Self.fixture
        let container = makeContainer(text)
        let reference = makeContainer(text)

        let stops: [(String, Int)] = [
            ("title", 0),
            ("fence content", location(of: "let value", in: text, offset: 4)),
            ("math content", location(of: "x^2", in: text, offset: 1)),
            ("table cell", location(of: "| one", in: text, offset: 3)),
            ("quoted table last row", location(of: "rows", in: text, offset: 1)),
            ("alert body", location(of: "Second alert", in: text, offset: 3)),
            ("multi-line emphasis, second line", location(of: "continues on", in: text, offset: 4)),
            ("badge", location(of: "Build", in: text, offset: 2)),
            ("task item", location(of: "task item", in: text, offset: 2)),
            ("plain quote", location(of: "plain quote", in: text, offset: 2)),
            ("last prose", (text as NSString).length - 5),
            ("math content again", location(of: "x^2", in: text, offset: 1)),
            ("quoted table first row", location(of: "> | k", in: text, offset: 4)),
            ("document start", 0),
            ("alert header", location(of: "[!NOTE]", in: text, offset: 3)),
            ("table cell again", location(of: "| two", in: text, offset: 3)),
            ("fence delimiter", location(of: "```swift", in: text, offset: 1)),
            ("prose between", location(of: "number 140 ", in: text, offset: 4))
        ]
        for (name, caret) in stops {
            moveCaret(container, to: caret)
            assertMatchesFullRender(container, reference: reference, step: "caret to \(name) (\(caret))")
        }
    }

    func testEditsAcrossTheDocumentMatchFullRenders() {
        let text = Self.fixture
        let container = makeContainer(text)
        let reference = makeContainer(text)

        let spots: [(String, Int)] = [
            ("prose", location(of: "number 10 ", in: text, offset: 4)),
            ("fence content", location(of: "let value", in: text, offset: 4)),
            ("math content", location(of: "x^2", in: text, offset: 1)),
            ("table cell", location(of: "| one", in: text, offset: 3)),
            ("quoted table row", location(of: "quoted | 1", in: text, offset: 3)),
            ("alert body", location(of: "First alert", in: text, offset: 3)),
            ("multi-line emphasis", location(of: "continues on", in: text, offset: 4)),
            ("badge text", location(of: "trailing words", in: text, offset: 3)),
            ("list item", location(of: "item three", in: text, offset: 3)),
            ("plain quote", location(of: "Another quote", in: text, offset: 3))
        ]
        for (name, spot) in spots {
            moveCaret(container, to: spot)
            type(container, replacing: NSRange(location: spot, length: 0), with: "x")
            assertMatchesFullRender(container, reference: reference, step: "typing in \(name) (\(spot))")
            type(container, replacing: NSRange(location: spot, length: 1), with: "")
            assertMatchesFullRender(container, reference: reference, step: "deleting in \(name) (\(spot))")
        }
    }

    /// The space below a table depends on the blocks on both sides of a blank
    /// line, so an edit to either one has to reach it.
    func testEditsBesideTheBlankLineBelowATableMatchFullRenders() {
        let container = makeContainer(Self.fixture)
        let reference = makeContainer(Self.fixture)
        func edit(_ marker: String, offset: Int = 0, length: Int = 0, with text: String, step: String) {
            let start = location(of: marker, in: container.textView.string, offset: offset)
            type(container, replacing: NSRange(location: start, length: length), with: text)
            assertMatchesFullRender(container, reference: reference, step: step)
        }
        let next = "Filler paragraph number 76 "
        edit(next, with: "# ", step: "the paragraph becomes a heading")
        edit("# " + next, length: 2, with: "", step: "the heading becomes a paragraph")
        edit(next, with: "- ", step: "the paragraph becomes a list item")
        edit("- " + next, length: 2, with: "", step: "the list item becomes a paragraph")
        edit("| --- | --- |\n| one", length: 13, with: "", step: "the table loses its separator")
        edit("| Name | Value |\n", offset: 17, with: "| --- | --- |", step: "the table gets its separator back")
        edit("| two | 2 |\n", length: 12, with: "", step: "the last row goes")
        edit("| one | 1 |\n", offset: 11, with: "\n| two | 2 |", step: "a last row is added")
        edit("[!NOTE]", length: 7, with: "NOTE", step: "a callout becomes a quote")
        edit("> NOTE", offset: 2, length: 4, with: "[!NOTE]", step: "the quote becomes a callout")
    }

    func testEditsInAQuotedTableMatchFullRenders() {
        let container = makeContainer(Self.fixture)
        let reference = makeContainer(Self.fixture)
        func edit(_ marker: String, offset: Int, length: Int, with text: String, step: String) {
            let start = location(of: marker, in: container.textView.string, offset: offset)
            type(container, replacing: NSRange(location: start, length: length), with: text)
            assertMatchesFullRender(container, reference: reference, step: step)
            moveCaret(container, to: 0)
            assertMatchesFullRender(container, reference: reference, step: step + ", then the caret leaves")
        }
        edit("> | --- | --- |", offset: 2, length: 13, with: "-------", step: "the separator loses its pipes")
        edit("> -------", offset: 2, length: 7, with: "| --- | --- |", step: "the separator gets them back")
        edit("> | quoted | 1 |", offset: 2, length: 14, with: "quoted 1", step: "a row becomes text")
        edit("> quoted 1", offset: 2, length: 8, with: "| quoted | 1 |", step: "the text becomes a row")
        edit("> | quoted", offset: 0, length: 2, with: "", step: "a row leaves the quote")
        edit("| quoted", offset: 0, length: 0, with: "> ", step: "the row returns to the quote")
        edit("> | k | v |\n", offset: 0, length: 12, with: "", step: "the header goes")
    }

    /// The caret stays in formatted text that wraps while the text above it gets longer or
    /// shorter, as when a task is checked with the mouse or a change is undone.
    func testEditsAboveWrappedFormattingMatchFullRenders() {
        let container = makeContainer(Self.fixture)
        let reference = makeContainer(Self.fixture)
        for (length, text) in [(0, String(repeating: "more ", count: 60)), (300, ""), (0, "x")] {
            moveCaret(container, to: location(of: "continues on", in: container.textView.string, offset: 4))
            let start = location(of: "number 3 ", in: container.textView.string, offset: 9)
            type(container, replacing: NSRange(location: start, length: length), with: text)
            assertMatchesFullRender(container, reference: reference, step: "\(length) replaced by \(text.count)")
        }
    }

    func testLeavingEachMultiLineConstructReconcealsItWholly() {
        let text = Self.fixture
        let container = makeContainer(text)
        let reference = makeContainer(text)
        let farAway = location(of: "number 230 ", in: text, offset: 4)

        let inside: [(String, Int)] = [
            ("fence", location(of: "print(value)", in: text, offset: 3)),
            ("math block", location(of: "x^2", in: text, offset: 1)),
            ("table", location(of: "| two", in: text, offset: 3)),
            ("quoted table, last row", location(of: "rows", in: text, offset: 1)),
            ("quoted table, middle row", location(of: "quoted | 1", in: text, offset: 1)),
            ("alert", location(of: "Second alert", in: text, offset: 3)),
            ("multi-line emphasis", location(of: "continues on", in: text, offset: 4)),
            ("badge", location(of: "Build", in: text, offset: 2))
        ]
        for (name, caret) in inside {
            moveCaret(container, to: caret)
            moveCaret(container, to: farAway)
            assertMatchesFullRender(
                container,
                reference: reference,
                step: "leaving the \(name) for the end of the document"
            )
            moveCaret(container, to: 0)
            assertMatchesFullRender(container, reference: reference, step: "returning to the start after the \(name)")
        }
    }
}
