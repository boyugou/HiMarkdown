import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Container-level interaction regressions: render-window expansion, link
/// hover availability, code-gated pair deletion, Escape math exit, document
/// swaps, and multi-range structured replacements.
final class MarkdownTextViewContainerInteractionTests: XCTestCase {
    @MainActor
    func testSaveAsKeepsSelectionOnTheSameWordBelowRewrittenDestinations() {
        let container = MarkdownTextViewContainer()
        let original = URL(fileURLWithPath: "/fixture/South station/Index.md")
        let copy = URL(fileURLWithPath: "/fixture/Copies/Index.md")
        let source = "🧭 [Detail](detail.md)\n\nA ![map](map.png)\n\nFollowing paragraph"
        let updated = "🧭 [Detail](../South%20station/detail.md)\n\nA ![map](../South%20station/map.png)\n\nFollowing paragraph"
        container.documentURL = original
        container.updateText(source)
        container.textView.setSelectedRange((source as NSString).range(of: "paragraph"))

        container.documentURL = copy
        container.updateTextDeferringRender(updated, relocatingFrom: original)

        XCTAssertEqual(container.textView.selectedRange(), (updated as NSString).range(of: "paragraph"))
    }

    @MainActor
    func testRenderExpansionCoversTheWholeSelection() {
        // A multi-paragraph drag must widen the partial render to every
        // selected paragraph; covering only the start paragraph left markup
        // in later selected paragraphs concealed until a full render.
        let container = MarkdownTextViewContainer()
        let source = "first **a** line\n\nsecond **b** line\n"
        container.updateText(source)
        let ns = source as NSString
        let selection = NSRange(location: 0, length: ns.range(of: "**b**").location + 2)

        let expansion = container.renderExpansionRange(
            for: selection,
            source: ns,
            fullRange: NSRange(location: 0, length: ns.length)
        )
        XCTAssertTrue(
            NSLocationInRange(ns.range(of: "second").location, expansion),
            "the second paragraph is inside the partial render window: \(expansion)"
        )
    }

    @MainActor
    func testLinkActivationAvailabilityTracksLinkSpans() {
        let container = MarkdownTextViewContainer()
        let source = "see [docs](https://example.com) here"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let inLink = (source as NSString).range(of: "docs").location
        XCTAssertTrue(container.linkActivationAvailable(at: inLink))
        XCTAssertFalse(container.linkActivationAvailable(at: 0))
    }

    @MainActor
    func testEmptyPairDeletionDeclinesInsideACodeBlock() {
        // Adjacent literal backticks inside a fence are content, not an
        // auto-paired empty pair: backspace deletes one character.
        let container = MarkdownTextViewContainer()
        let source = "```\nab``cd\n```\n"
        container.updateText(source)
        let caret = (source as NSString).range(of: "``cd").location + 1
        container.textView.setSelectedRange(NSRange(location: caret, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertFalse(container.applyEmptyMarkupPairDeletionEdit())
        XCTAssertEqual(container.textView.string, source)
    }

    @MainActor
    func testEmptyPairDeletionPreservesAdjacentFormattingWithCachedOrDeferredParse() {
        for deferred in [false, true] {
            let container = MarkdownTextViewContainer()
            let source = "__*one***two** end__"
            if deferred { container.updateTextDeferringRender(source) } else { container.updateText(source) }
            container.textView.setSelectedRange(NSRange(location: 7, length: 0))
            XCTAssertFalse(container.applyEmptyMarkupPairDeletionEdit())
            container.textView.setSelectedRange(NSRange(location: 6, length: 0))
            XCTAssertFalse(container.applyEmptyMarkupPairForwardDeletionEdit())
            XCTAssertEqual(container.textView.string, source)
        }
    }

    @MainActor
    func testTypingTheClosingDisplayMathFenceMovesToAnEditableParagraph() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let bodyFont = try XCTUnwrap(container.renderer.bodyTypingAttributes[.font] as? NSFont)
        for ending in ["\n", "\r\n"] {
            let unclosed = "$$" + ending + "x+y" + ending + "$"
            for following in ["", "Following paragraph"] {
                source = following.isEmpty ? unclosed : unclosed + ending + following
                container.updateText(source)
                view.setSelectedRange(NSRange(location: unclosed.utf16.count, length: 0))
                view.insertText("$", replacementRange: NSRange(location: NSNotFound, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                let closed = unclosed + "$" + ending
                XCTAssertEqual(source, closed + following)
                XCTAssertEqual(view.selectedRange(), NSRange(location: closed.utf16.count, length: 0))
                if following.isEmpty {
                    let insertionFont = try XCTUnwrap(view.typingAttributes[.font] as? NSFont)
                    XCTAssertEqual(insertionFont.pointSize, bodyFont.pointSize, accuracy: 0.01)
                }
                view.insertText("After ", replacementRange: NSRange(location: NSNotFound, length: 0))
                XCTAssertEqual(source, closed + "After " + following)
            }
        }
    }

    @MainActor
    func testDisplayMathTypingFromAnEmptyDocument() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let insertion = NSRange(location: NSNotFound, length: 0)

        view.insertText("$", replacementRange: insertion)
        view.insertText("$", replacementRange: insertion)
        view.insertNewline(nil)
        view.insertText("a", replacementRange: insertion)
        view.insertNewline(nil)
        view.insertText("$", replacementRange: insertion)
        view.insertText("$", replacementRange: insertion)

        XCTAssertEqual(source, "$$\na\n$$\n")
        XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(view.blockImageGlyphDrawRects().count, 1)
        let bodyFont = try XCTUnwrap(editor.container.renderer.bodyTypingAttributes[.font] as? NSFont)
        let insertionFont = try XCTUnwrap(view.typingAttributes[.font] as? NSFont)
        XCTAssertEqual(insertionFont.pointSize, bodyFont.pointSize, accuracy: 0.01)
        view.insertText("b", replacementRange: insertion)
        XCTAssertEqual(source, "$$\na\n$$\nb")
    }

    @MainActor
    func testEscapeInsideMathBlockParksCaretPastTheBlock() {
        let container = MarkdownTextViewContainer()
        let source = "$$\nx+y\n$$\nafter text\n"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 4, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(container.exitActiveMathBlockOnEscape())
        XCTAssertEqual(
            container.textView.selectedRange(),
            NSRange(location: (source as NSString).range(of: "after text").location, length: 0),
            "the caret lands on the following editable line"
        )
        XCTAssertFalse(container.exitActiveMathBlockOnEscape(), "outside the block Escape keeps its default meaning")
    }

    @MainActor
    func testEscapeAtDisplayMathEndKeepsATextInsertionPosition() {
        let container = MarkdownTextViewContainer()
        let source = "$$\r\na+b\r\n$$"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(container.exitActiveMathBlockOnEscape())
        XCTAssertEqual(container.textView.string, source + "\r\n")
        XCTAssertEqual(container.textView.selectedRange().location, source.utf16.count + 2)
        XCTAssertFalse(container.exitActiveMathBlockOnEscape())
    }

    @MainActor
    func testClosingDollarInVerbatimAndSourceViewsStaysLiteral() {
        let container = MarkdownTextViewContainer()
        for source in ["```md\n$$\nx+y\n$\n```", "$$\nx+y\n$"] {
            container.sourceCodeMode = !source.hasPrefix("```")
            container.updateText(source)
            let location = (source as NSString).range(of: "\n$", options: .backwards).upperBound
            container.textView.setSelectedRange(NSRange(location: location, length: 0))
            container.textView.insertText("$", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(
                container.textView.string,
                (source as NSString).replacingCharacters(in: NSRange(location: location, length: 0), with: "$")
            )
        }
    }

    @MainActor
    func testDeferredFullTextSwapDropsPreviousDocumentParseState() {
        // On the deferred-render swap path a keystroke can land before the
        // scheduled render. Planning against the outgoing document's blocks
        // would splice the old parse into the new text, so the swap must drop
        // the prior parse and route that first edit to a full reparse.
        let container = MarkdownTextViewContainer()
        container.updateText("# Old doc\n\nOld **content** here.\n")
        XCTAssertNotNil(container.lastRenderedDocument)

        let big = String(repeating: "New paragraph line.\n\n", count: 4_000)
        container.updateTextDeferringRender(big)

        XCTAssertNil(container.lastRenderedDocument)
        XCTAssertNil(container.lastRenderedReparseBlocks)
        container.recordPendingSourceEdit(affectedRange: NSRange(location: 10, length: 0))
        XCTAssertEqual(
            container.pendingReparseRange,
            NSRange(location: 0, length: (big as NSString).length)
        )
    }

    @MainActor
    func testMultiRangeStructuredReplacementsKeepLaterSpansAligned() throws {
        // Multi-range structured edits record their reparse windows BEFORE the
        // replacements apply. Each lower-located replacement with a nonzero
        // length delta shifts the text a higher window described; without
        // remapping, the accumulated union cuts the slice mid-line and the
        // splice drops spans (here the strong span) that a full parse keeps.
        let container = MarkdownTextViewContainer()
        let source = "Aaaa x bbbb\n\nCccc y **bold tail**\n\nPadding paragraph one with words.\n\nPadding paragraph two with words.\n\nPadding paragraph three with words.\n"
        container.updateText(source)
        let ns = source as NSString

        container.applyStructuredReplacements(
            [
                (range: ns.range(of: "y"), replacement: "yy"),
                (range: ns.range(of: "x"), replacement: "xxx"),
            ],
            selectedRangeAfterEdit: NSRange(location: 0, length: 0)
        )
        container.applyMarkdownRendering(preservingSelection: true)

        let full = MarkdownParser().parse(container.textView.string)
        let rendered = try XCTUnwrap(container.lastRenderedDocument)
        XCTAssertEqual(
            rendered.spans.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
                $1.sourceRange.location,
                $1.sourceRange.length
            ) },
            full.spans.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
                $1.sourceRange.location,
                $1.sourceRange.length
            ) }
        )
        XCTAssertEqual(
            rendered.blocks.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
                $1.sourceRange.location,
                $1.sourceRange.length
            ) },
            full.blocks.sorted { ($0.sourceRange.location, $0.sourceRange.length) < (
                $1.sourceRange.location,
                $1.sourceRange.length
            ) }
        )
    }

    @MainActor
    func testAwaitingFirstLayoutInstallsTextWithoutRendering() {
        // The makeNSView path installs the text and leaves styling to the
        // first real-width layout pass; a width-0 render would be discarded
        // and re-done there, doubling open cost.
        let container = MarkdownTextViewContainer()
        container.updateTextAwaitingFirstLayout("# Title\n\nBody **bold** text.\n")

        XCTAssertEqual(container.textView.string, "# Title\n\nBody **bold** text.\n")
        XCTAssertNil(container.lastRenderedDocument, "no render before the first layout")
        XCTAssertNil(container.lastRenderedSnapshot)
    }

    @MainActor
    func testStaleParseReturnStillBreaksParagraphsWithoutAFullParse() {
        // Return inside the render debounce (text version ahead of the last
        // render) must not re-parse the document; the line-local prose gate
        // still allows the paragraph break on a prose line.
        let container = MarkdownTextViewContainer()
        container.updateText("alpha beta\n\nsecond paragraph\n")
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: 5, length: 0), with: "x")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertTrue(container.applyParagraphBreakReturnEdit(in: NSRange(location: 6, length: 0)))
        XCTAssertTrue(
            container.textView.string.hasPrefix("alphax\n\n beta") || container.textView.string
                .hasPrefix("alphax\n\nbeta")
        )
    }

    @MainActor
    func testStaleParseReturnDeclinesInsideACodeBlock() {
        let container = MarkdownTextViewContainer()
        let source = "```\ncode line\n```\n"
        container.updateText(source)
        let caret = (source as NSString).range(of: "line").location
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: caret, length: 0), with: "x")
        container.textView.setSelectedRange(NSRange(location: caret + 1, length: 0))

        XCTAssertFalse(container.applyParagraphBreakReturnEdit(in: container.textView.selectedRange()))
    }

    @MainActor
    func testIdenticalNewDocumentSessionStartsWithEmptyUndoHistory() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        var source = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        container.textView.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        let sessionA = UUID()
        container.installDocumentSession(sessionA)
        container.updateText("")
        container.textView.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        container.textView.undoManager?.undo()
        XCTAssertTrue(container.textView.undoManager?.canRedo == true)

        container.installDocumentSession(sessionA)
        XCTAssertTrue(container.textView.undoManager?.canRedo == true, "same session keeps its history")

        container.installDocumentSession(UUID())
        container.updateText("")
        XCTAssertFalse(container.textView.undoManager?.canRedo == true, "a new session starts clean")
    }

    @MainActor
    func testRenderExpansionCoversTheWholeMultiLineSpan() {
        // A span crossing a soft break reveals as a whole; the window must
        // include BOTH lines or entering half-reveals it and leaving leaves
        // the far delimiter revealed indefinitely.
        let container = MarkdownTextViewContainer()
        let source = "x\n\na **bo\nld** c\n\ny\n"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let ns = source as NSString
        let caretInSecondLine = ns.range(of: "ld**").location + 1
        let expansion = container.renderExpansionRange(
            for: NSRange(location: caretInSecondLine, length: 0),
            source: ns,
            fullRange: NSRange(location: 0, length: ns.length)
        )
        XCTAssertTrue(
            NSLocationInRange(ns.range(of: "**bo").location, expansion),
            "the opening delimiter's line is inside the window: \(expansion)"
        )
    }
}
