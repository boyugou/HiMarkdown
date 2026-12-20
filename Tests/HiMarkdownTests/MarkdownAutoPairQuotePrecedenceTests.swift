import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Quote auto-pairing and Smart Punctuation both claim a typed `"`/`'`. The
/// contract: with Smart Punctuation on, a quote typed in prose becomes a single
/// directional curly quote (not a straight `""`/`''` pair); inside a literal
/// region (code/math) — where Smart Punctuation stays literal — straight pairing
/// still applies; a selection is always wrapped because a directional quote
/// cannot wrap a run. With Smart Punctuation off, auto-pairing owns quotes.
@MainActor
final class MarkdownAutoPairQuotePrecedenceTests: XCTestCase {
    private let smartKey = EditorPreferences.smartPunctuationKey
    private let autoPairKey = EditorPreferences.autoPairDelimitersKey
    private var savedSmart: Any?
    private var savedAutoPair: Any?

    override func setUp() async throws {
        try await super.setUp()
        savedSmart = UserDefaults.standard.object(forKey: smartKey)
        savedAutoPair = UserDefaults.standard.object(forKey: autoPairKey)
        UserDefaults.standard.set(true, forKey: autoPairKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedSmart, forKey: smartKey)
        UserDefaults.standard.set(savedAutoPair, forKey: autoPairKey)
        try await super.tearDown()
    }

    private let leftDouble = "\u{201C}"
    private let rightDouble = "\u{201D}"

    func testSmartDashesPreserveMarkdownSeparatorsAsTheyAreTyped() {
        UserDefaults.standard.set(true, forKey: smartKey)
        for line in ["| :--- | ---: |", "  ---", "> ---", "Answer -- yes"] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            for character in line {
                view.insertText(String(character), replacementRange: view.selectedRange())
                host.container.applyMarkdownRendering(preservingSelection: true)
            }
            if line.hasPrefix("Answer") {
                XCTAssertTrue(["Answer – yes", "Answer — yes"].contains(view.string))
            } else {
                XCTAssertEqual(view.string, line)
            }
        }
    }

    func testSmartPunctuationOnTypesCurlyQuoteInProseNotStraightPair() {
        UserDefaults.standard.set(true, forKey: smartKey)
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("ab")
        editor.container.textView.setSelectedRange(NSRange(location: 2, length: 0))

        editor.container.textView.insertText("\"", replacementRange: NSRange(location: 2, length: 0))

        XCTAssertEqual(
            editor.container.textView.string,
            "ab\(rightDouble)",
            "a quote after a letter is a closing curly quote, not a straight pair"
        )
        XCTAssertFalse(editor.container.textView.string.contains("\"\""), "no straight `\"\"` pair should be inserted")
    }

    func testSmartPunctuationOffAutoPairsStraightQuoteInProse() {
        UserDefaults.standard.set(false, forKey: smartKey)
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("ab")
        editor.container.textView.setSelectedRange(NSRange(location: 2, length: 0))

        editor.container.textView.insertText("\"", replacementRange: NSRange(location: 2, length: 0))

        XCTAssertEqual(
            editor.container.textView.string,
            "ab\"\"",
            "with Smart Punctuation off, the quote auto-pairs straight"
        )
    }

    func testSmartPunctuationOnStillStraightPairsInsideInlineCode() {
        UserDefaults.standard.set(true, forKey: smartKey)
        let editor = makeMarkdownTextViewFocusedEditor()
        // Caret inside the inline-code content `let x` so the rendered
        // `.hiMarkdownInlineCode` attribute marks a literal region.
        editor.container.updateText("`let x`")
        editor.container.applyMarkdownRendering(preservingSelection: false)
        let caret = ("`let x`" as NSString).range(of: "x").location + 1
        editor.container.textView.setSelectedRange(NSRange(location: caret, length: 0))

        editor.container.textView.insertText("\"", replacementRange: NSRange(location: caret, length: 0))

        XCTAssertTrue(
            editor.container.textView.string.contains("\"\""),
            "inside inline code the quote pairs straight; Smart Punctuation stays literal there"
        )
        XCTAssertFalse(editor.container.textView.string.contains(leftDouble), "no curly quote inside code")
        XCTAssertFalse(editor.container.textView.string.contains(rightDouble), "no curly quote inside code")
    }

    func testSmartPunctuationOnWrapsSelectionWithStraightQuotes() {
        UserDefaults.standard.set(true, forKey: smartKey)
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.updateText("word")
        editor.container.textView.setSelectedRange(NSRange(location: 0, length: 4))

        editor.container.textView.insertText("\"", replacementRange: NSRange(location: 0, length: 4))

        XCTAssertEqual(
            editor.container.textView.string,
            "\"word\"",
            "a selection is wrapped with straight quotes; a directional quote cannot wrap a run"
        )
    }
}

/// Pure parsed-document tests for the literal-typing-context predicates, mirroring
/// the math-gate tests so the contract is verifiable without an AppKit container.
final class MarkdownLiteralTypingContextTests: XCTestCase {
    private func parse(_ source: String) -> ParsedMarkdown {
        MarkdownParser().parse(source)
    }

    func testInlineCodeSpanIsDetectedAsCodeAndLiteral() {
        let source = "a `code` b"
        let doc = parse(source)
        let inside = (source as NSString).range(of: "code").location + 1
        XCTAssertTrue(MarkdownTextViewContainer.locationIsInCode(inside, blocks: doc.blocks, spans: doc.spans))
        XCTAssertTrue(MarkdownTextViewContainer.locationIsInLiteralTypingContext(
            inside,
            blocks: doc.blocks,
            spans: doc.spans
        ))
        XCTAssertFalse(
            MarkdownTextViewContainer.locationIsInCode(0, blocks: doc.blocks, spans: doc.spans),
            "leading prose is not code"
        )
    }

    func testFencedCodeBlockIsDetectedAsCode() {
        let source = "```\nlet x = 1\n```\n"
        let doc = parse(source)
        let inside = (source as NSString).range(of: "let x").location + 1
        XCTAssertTrue(MarkdownTextViewContainer.locationIsInCode(inside, blocks: doc.blocks, spans: doc.spans))
    }

    func testProseIsNeitherCodeNorLiteral() {
        let source = "just some prose"
        let doc = parse(source)
        XCTAssertFalse(MarkdownTextViewContainer.locationIsInCode(4, blocks: doc.blocks, spans: doc.spans))
        XCTAssertFalse(MarkdownTextViewContainer.locationIsInLiteralTypingContext(
            4,
            blocks: doc.blocks,
            spans: doc.spans
        ))
    }

    func testMathIsLiteralButNotCode() {
        let source = "a $x+1$ b"
        let doc = parse(source)
        XCTAssertFalse(MarkdownTextViewContainer.locationIsInCode(4, blocks: doc.blocks, spans: doc.spans))
        XCTAssertTrue(MarkdownTextViewContainer.locationIsInLiteralTypingContext(
            4,
            blocks: doc.blocks,
            spans: doc.spans
        ))
    }
}
