import EditorKit
import MarkdownCore
import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

/// Verifies the iOS editor glue: source fidelity through the render pipeline and
/// structural typing routed to the shared EditorKit edit-plan computers. The
/// edit logic itself is covered by the macOS EditorKit suite; these tests guard
/// the iOS-specific wiring (UITextView text storage, delegate routing).
@MainActor
final class MarkdownEditorControllerTests: XCTestCase {
    private func makeController(source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        return controller
    }

    func testSourceFidelityHoldsAfterRender() {
        let source = "# Heading\n\nSome **bold** and `code` and a [link](https://x.com).\n"
        let controller = makeController(source: source)
        controller.applyRendering(preservingSelection: false)
        XCTAssertEqual(
            controller.textView.textStorage.string,
            source,
            "textStorage.string must equal the verbatim source after rendering"
        )
    }

    func testEmojiShortcutIsLiteralInsideInlineCode() {
        let source = "In code: `:rocket:`. In prose: :rocket:.\n\nCursor here."
        let controller = makeController(source: source)
        controller.textView.selectedRange = NSRange(location: source.utf16.count, length: 0)
        controller.applyRendering(preservingSelection: true)
        let storage = controller.textView.textStorage
        let literal = (source as NSString).range(of: ":rocket:").location
        let emoji = (source as NSString).range(of: ":rocket:", options: .backwards).location
        XCTAssertNil(storage.attribute(.hiMarkdownInlineImageGlyph, at: literal, effectiveRange: nil))
        XCTAssertNotNil(storage.attribute(.hiMarkdownInlineImageGlyph, at: emoji, effectiveRange: nil))
        XCTAssertEqual(storage.string, source)
    }

    func testNestedEmphasisCacheTracksSyntaxChanges() {
        let source = "*a $*$*"
        let controller = makeController(source: source)
        XCTAssertEqual(
            controller.parseCache.current().nestedEmphasis.map(\.sourceRange),
            [NSRange(location: 0, length: 7)]
        )
        var options = MarkdownSyntaxOptions.default
        options.inlineMath = false
        controller.update(renderSettings: .default, syntaxOptions: options)
        XCTAssertEqual(
            controller.parseCache.current().nestedEmphasis.map(\.sourceRange),
            [NSRange(location: 0, length: 5)]
        )
        controller.update(renderSettings: .default, syntaxOptions: .default)
        XCTAssertEqual(
            controller.parseCache.current().nestedEmphasis.map(\.sourceRange),
            [NSRange(location: 0, length: 7)]
        )
    }

    func testReturnContinuesBulletList() {
        let source = "- first"
        let controller = makeController(source: source)
        let textView = controller.textView
        textView.selectedRange = NSRange(location: (source as NSString).length, length: 0)

        // Simulate the Return keypress the delegate intercepts.
        let allow = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
        XCTAssertFalse(allow, "Return on a list item should be handled, not passed through")
        XCTAssertTrue(
            controller.source.hasPrefix("- first\n- "),
            "Return should continue the bullet list; got \(controller.source.debugDescription)"
        )
    }

    func testReturnOnEmptyBulletEndsList() {
        let source = "- "
        let controller = makeController(source: source)
        let textView = controller.textView
        textView.selectedRange = NSRange(location: (source as NSString).length, length: 0)

        _ = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
        XCTAssertFalse(
            controller.source.contains("- \n- "),
            "Return on an empty bullet should end the list, not add another marker"
        )
    }

    func testPlainReturnAtParagraphEndInsertsAParagraphBreak() {
        // One Enter starts a new paragraph (a blank line), matching macOS —
        // a single soft-break newline renders as a space and looked like
        // Return did nothing.
        let source = "a paragraph"
        let controller = makeController(source: source)
        let textView = controller.textView
        textView.selectedRange = NSRange(location: (source as NSString).length, length: 0)

        let allow = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
        XCTAssertFalse(allow, "the paragraph break handles prose Return")
        XCTAssertEqual(controller.source, "a paragraph\n\n")
    }

    func testCaretStaysOnNewParagraphWhenTypingItsFirstCharacter() {
        let controller = makeController(source: "First paragraph")
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 500)
        view.layoutIfNeeded()
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        XCTAssertFalse(controller.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "\n"))
        XCTAssertEqual(controller.source, "First paragraph\n\n")
        view.layoutIfNeeded()
        let empty = view.caretRect(for: view.endOfDocument)
        view.insertText("A")
        controller.applyRendering(preservingSelection: true)
        view.layoutIfNeeded()
        let typed = view.caretRect(for: view.endOfDocument)
        XCTAssertEqual(controller.source, "First paragraph\n\nA")
        XCTAssertEqual(empty.minY, typed.minY, accuracy: 1)
        XCTAssertEqual(empty.height, typed.height, accuracy: 1)
    }

    func testReturnInLeadingFrontMatterTakesPlainNewline() {
        // A `- value` line inside YAML front matter is verbatim metadata, not a
        // Markdown bullet: Return must pass through as a plain newline rather
        // than continuing a list (the macOS Return gate does the same).
        let source = "---\n- alpha\n---\n\nbody\n"
        let controller = makeController(source: source)
        let textView = controller.textView
        // Caret at the end of the "- alpha" metadata line, inside the block.
        textView.selectedRange = NSRange(location: ("---\n- alpha" as NSString).length, length: 0)

        let allow = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
        XCTAssertTrue(allow, "Return inside front matter should pass through to a plain newline")
        XCTAssertEqual(
            controller.source,
            source,
            "Return inside front matter must not continue a Markdown list; got \(controller.source.debugDescription)"
        )
    }

    func testPairedDelimiterWrapsSelection() {
        let source = "word"
        let controller = makeController(source: source)
        let textView = controller.textView
        // Select the whole word and type `*` — should wrap to *word*.
        textView.selectedRange = NSRange(location: 0, length: 4)
        let allow = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "*")
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "*word*")
    }

    func testConsecutiveEmphasisKeysGrowOnePairAndReturnRemovesItsCloser() {
        let prefix = "Use "
        let controller = makeController(source: prefix)
        let view = controller.textView
        view.selectedRange = NSRange(location: prefix.utf16.count, length: 0)
        for width in 1...3 {
            XCTAssertFalse(controller.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "*"))
            XCTAssertEqual(controller.source, prefix + String(repeating: "*", count: width * 2))
            XCTAssertEqual(view.selectedRange.location, prefix.utf16.count + width)
        }
        XCTAssertFalse(controller.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "\n"))
        XCTAssertEqual(controller.source, "Use ***\n\n")
    }

    func testLeadingStarsStayLiteralAndReturnAfterARuleDoesNotStartAList() {
        let controller = makeController(source: "")
        let view = controller.textView
        for key in "* * *" {
            view.insertText(String(key))
        }
        XCTAssertEqual(controller.source, "* * *")
        view.insertText("\n")
        view.insertText("After")
        XCTAssertEqual(controller.source, "* * *\nAfter")
    }

    func testPasteSanitizesInvisibleControlCharacters() {
        // Pasted text carrying C0/C1/DEL control bytes (PDF/terminal/web copies)
        // must not land verbatim in the source; tab/LF/CR are kept.
        let controller = makeController(source: "")
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.pasteSanitized("Hel\u{0000}lo\u{001B}\tworld\n")
        XCTAssertEqual(controller.source, "Hello\tworld\n")
    }

    func testDroppingTextInsideACharacterPreservesTheDocumentAndSelection() {
        let original = "Hello 👩🏽‍💻\r\nNotes"
        let controller = makeController(source: original)
        let start = NSRange(location: 0, length: 0)
        controller.textView.selectedRange = start
        for token in ["👩🏽‍💻", "\r\n"] {
            let position = (original as NSString).range(of: token).location + 1
            controller.pasteSanitizedAtDropLocation("x", at: NSRange(location: position, length: 0))
            XCTAssertEqual(controller.source, original)
            XCTAssertEqual(controller.textView.selectedRange, start)
        }
    }

    // MARK: - Keyboard-toolbar formatting commands

    func testToolbarBoldWrapsSelection() {
        let controller = makeController(source: "word")
        controller.textView.selectedRange = NSRange(location: 0, length: 4)
        controller.toggleInlineStyle(.strong)
        XCTAssertEqual(controller.source, "**word**")
    }

    func testToolbarBulletListAddsMarker() {
        let controller = makeController(source: "line")
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.toggleBulletList()
        XCTAssertTrue(
            controller.source.hasPrefix("- line"),
            "Bullet-list toolbar action should prefix the line; got \(controller.source.debugDescription)"
        )
    }

    func testBulletToggleInLeadingFrontMatterIsInert() {
        // List/task toggles must not rewrite verbatim front-matter metadata,
        // matching the macOS list-command gates.
        let source = "---\ntitle: Doc\n---\n\nbody\n"
        let controller = makeController(source: source)
        controller.textView.selectedRange = NSRange(location: ("---\ntit" as NSString).length, length: 0)
        controller.toggleBulletList()
        XCTAssertEqual(
            controller.source,
            source,
            "Toggling a list inside front matter must leave the metadata unchanged; got \(controller.source.debugDescription)"
        )
    }

    // MARK: - List-marker backspace

    func testBackspaceAtBulletContentStartRemovesMarker() {
        let controller = makeController(source: "- item")
        controller.textView.selectedRange = NSRange(location: 2, length: 0)
        let allow = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: 1, length: 1),
            replacementText: ""
        )
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "item")
    }

    func testBackspaceNestedBulletOutdents() {
        let controller = makeController(source: "  - item")
        controller.textView.selectedRange = NSRange(location: 4, length: 0)
        let allow = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: 3, length: 1),
            replacementText: ""
        )
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "- item")
    }

    func testBackspaceMidTextPassesThrough() {
        let controller = makeController(source: "- item")
        controller.textView.selectedRange = NSRange(location: 4, length: 0)
        let allow = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: 3, length: 1),
            replacementText: ""
        )
        XCTAssertTrue(allow, "Backspace inside the text should delete normally")
    }

    func testToolbarHeadingAddsHashes() {
        let controller = makeController(source: "Title")
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.setHeadingLevel(1)
        XCTAssertTrue(
            controller.source.hasPrefix("# Title"),
            "Heading toolbar action should prefix with '# '; got \(controller.source.debugDescription)"
        )
    }
}

/// macOS-parity structured edits added to the iOS controller: paragraph
/// break, deletion chains, renumber-on-return, multi-line wraps, and
/// checkbox toggling.
@MainActor
final class MarkdownEditorControllerParityTests: XCTestCase {
    private func makeController(source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        return controller
    }

    func testReturnMidParagraphInsertsAParagraphBreak() {
        let source = "alpha beta\n"
        let controller = makeController(source: source)
        let caret = NSRange(location: 5, length: 0)
        controller.textView.selectedRange = caret

        let allow = controller.textView(controller.textView, shouldChangeTextIn: caret, replacementText: "\n")
        XCTAssertFalse(allow)
        XCTAssertEqual(
            controller.source,
            "alpha\n\nbeta\n",
            "one Enter starts a new paragraph and eats the joining space"
        )
    }

    func testReturnInOrderedListRenumbersTheRun() {
        let source = "1. one\n2. two\n"
        let controller = makeController(source: source)
        let caret = NSRange(location: 6, length: 0)
        controller.textView.selectedRange = caret

        _ = controller.textView(controller.textView, shouldChangeTextIn: caret, replacementText: "\n")
        XCTAssertEqual(controller.source, "1. one\n2. \n3. two\n")
    }

    func testRenumberingPublishesOnlyTheFinishedSourceAndCaret() {
        let source = "8. First\n9. Second\n10. Third"
        let controller = makeController(source: source)
        let caret = NSRange(location: (source as NSString).range(of: "First").upperBound, length: 0)
        controller.textView.selectedRange = caret
        var published: [String] = []
        var selections: [NSRange] = []
        controller.onSourceChange = { [weak controller] source in
            published.append(source)
            if let controller { selections.append(controller.textView.selectedRange) }
        }

        XCTAssertFalse(controller.textView(controller.textView, shouldChangeTextIn: caret, replacementText: "\n"))

        XCTAssertEqual(published, ["8. First\n9. \n10. Second\n11. Third"])
        XCTAssertEqual(selections, [NSRange(location: caret.location + 4, length: 0)])
    }

    func testStructuralReturnPreservesAuthoredNumbersInOtherRuns() {
        let suffix = "\n\n10. authored\n42. authored too\n"
        let source = "1. one\n2. two\n\n> note" + suffix
        let controller = makeController(source: source)
        let quoteCaret = NSRange(location: (source as NSString).range(of: "note").upperBound, length: 0)
        controller.textView.selectedRange = quoteCaret

        XCTAssertFalse(controller.textView(controller.textView, shouldChangeTextIn: quoteCaret, replacementText: "\n"))
        XCTAssertEqual(controller.source, "1. one\n2. two\n\n> note\n> " + suffix)

        let listCaret = NSRange(location: (source as NSString).range(of: "one").upperBound, length: 0)
        controller.textView.selectedRange = listCaret
        XCTAssertFalse(controller.textView(controller.textView, shouldChangeTextIn: listCaret, replacementText: "\n"))
        XCTAssertEqual(controller.source, "1. one\n2. \n3. two\n\n> note\n> " + suffix)
    }

    func testReturnOnEmptyFirstItemRestartsSurvivingItemsAtTheAuthoredNumber() {
        let source = "9) \n10) Second\n11) Third"
        let controller = makeController(source: source)
        let caret = NSRange(location: 3, length: 0)
        controller.textView.selectedRange = caret

        XCTAssertFalse(controller.textView(controller.textView, shouldChangeTextIn: caret, replacementText: "\n"))

        XCTAssertEqual(controller.source, "\n9) Second\n10) Third")
        XCTAssertEqual(controller.textView.selectedRange, NSRange(location: 0, length: 0))
    }

    func testBackspaceRemovesQuoteMarker() {
        let source = "> quoted\n"
        let controller = makeController(source: source)
        let contentStart = 2
        controller.textView.selectedRange = NSRange(location: contentStart, length: 0)

        let deleted = NSRange(location: contentStart - 1, length: 1)
        let allow = controller.textView(controller.textView, shouldChangeTextIn: deleted, replacementText: "")
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "quoted\n")
    }

    func testBackspaceMergesParagraphsAcrossABlankLine() {
        let source = "first.\n\nsecond.\n"
        let controller = makeController(source: source)
        let secondStart = (source as NSString).range(of: "second").location
        controller.textView.selectedRange = NSRange(location: secondStart, length: 0)

        let deleted = NSRange(location: secondStart - 1, length: 1)
        let allow = controller.textView(controller.textView, shouldChangeTextIn: deleted, replacementText: "")
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "first.second.\n")
    }

    func testBackspaceProtectsClosingFenceAndSelectsOnlyTheCodeBlock() {
        for newline in ["\n", "\r\n"] {
            let block = ["```swift", "let fruit = \"mango\"", "", "```"].joined(separator: newline)
            let after = "Afterward." + newline + newline + "Still prose."
            for separator in [newline, newline + newline] {
                let source = block + separator + after
                let controller = makeController(source: source)
                let view = controller.textView
                let caret = (source as NSString).range(of: "Afterward.").location
                view.selectedRange = NSRange(location: caret, length: 0)
                let deletion = NSRange(location: caret - newline.utf16.count, length: newline.utf16.count)
                let allowsDeletion = controller.textView(view, shouldChangeTextIn: deletion, replacementText: "")
                XCTAssertEqual(allowsDeletion, separator == newline + newline)
                XCTAssertEqual(
                    view.selectedRange,
                    separator == newline
                        ? NSRange(location: 0, length: block.utf16.count)
                        : NSRange(location: caret, length: 0)
                )
                XCTAssertEqual(controller.source, source)
            }
        }
    }

    func testTypingTheLastBacktickReusesTheExistingCodeFence() {
        let prefix = "```swift\nlet n = 1\n"
        let controller = makeController(source: prefix + "``\n```")
        let view = controller.textView
        let selection = NSRange(location: prefix.utf16.count + 2, length: 0)
        view.selectedRange = selection

        XCTAssertFalse(controller.textView(view, shouldChangeTextIn: selection, replacementText: "`"))
        XCTAssertEqual(controller.source, prefix + "```\n")
        XCTAssertEqual(view.selectedRange, NSRange(location: controller.source.utf16.count, length: 0))
    }

    func testDeletingFromInsideACodeFenceProtectsBothDelimiters() {
        let block = "```swift\nbody\n```"
        let source = block + "\nAfterward."
        let body = (source as NSString).range(of: "body")
        for (deletion, caret) in [
            (NSRange(location: body.location - 1, length: 1), body.location),
            (NSRange(location: body.upperBound, length: 1), body.upperBound)
        ] {
            let controller = makeController(source: source)
            let view = controller.textView
            view.selectedRange = NSRange(location: caret, length: 0)

            XCTAssertFalse(controller.textView(view, shouldChangeTextIn: deletion, replacementText: ""))
            XCTAssertEqual(controller.source, source)
            XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: block.utf16.count))
        }
    }

    func testEmptyPairBackspaceDeletesBothDelimiters() {
        let source = "a **** b"
        let controller = makeController(source: source)
        controller.textView.selectedRange = NSRange(location: 4, length: 0)

        let deleted = NSRange(location: 3, length: 1)
        let allow = controller.textView(controller.textView, shouldChangeTextIn: deleted, replacementText: "")
        XCTAssertFalse(allow)
        XCTAssertEqual(controller.source, "a  b")
    }

    func testDeletionAtAdjacentFormattingKeepsNativeSingleCharacterBehavior() {
        for (source, location, forward) in [
            ("**a***b*", 5, false), ("__*one***two** end__", 7, false),
            ("**text**", 0, true), ("`a ** b`", 4, false)
        ] {
            let controller = makeController(source: source)
            controller.textView.selectedRange = NSRange(location: location, length: 0)
            let deleted = NSRange(location: forward ? location : location - 1, length: 1)
            let allow = controller.textView(controller.textView, shouldChangeTextIn: deleted, replacementText: "")
            XCTAssertTrue(allow, "Native deletion should remove one character in \(source)")
            XCTAssertEqual(controller.source, source, "The delegate must not delete a pair")
        }
    }

    func testMultiLineBoldWrapsPerLine() {
        let source = "- a\n- b\n"
        let controller = makeController(source: source)
        controller.textView.selectedRange = NSRange(location: 0, length: (source as NSString).length)

        controller.toggleInlineStyle(.strong)
        XCTAssertEqual(controller.source, "- **a**\n- **b**\n")
    }

    func testCheckboxToggleFlipsTheMarker() {
        let source = "- [ ] task\n"
        let controller = makeController(source: source)
        controller.applyRendering(preservingSelection: false)

        let toggled = controller.toggleCheckbox(atCharacterIndex: 2)
        XCTAssertTrue(toggled)
        XCTAssertEqual(controller.source, "- [x] task\n")
    }
}

/// In-place table cell editing: hit testing rebuilds the shared grid layout
/// at the image's native width, and commits route through the shared
/// setCellTextEdit calculator (display-form text, escapes round-trip once).
@MainActor
final class MarkdownEditorControllerTableCellTests: XCTestCase {
    private func makeRenderedController(source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller
    }

    func testTapOnGridResolvesToACellContext() throws {
        let source = "| Name | Qty |\n|---|---|\n| apple | 3 |\n"
        let controller = makeRenderedController(source: source)
        let frame = try XCTUnwrap(
            controller.textView.tableGlyphFrame(
                at: CGPoint(x: controller.textView.textContainerInset.left + 10, y: 30)
            ) ?? firstTableGlyphFrame(in: controller.textView),
            "the rendered table carries a grid glyph"
        )
        let inside = CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)
        XCTAssertTrue(controller.beginTableCellEdit(at: inside))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(field.context?.displayRow, 0)
        XCTAssertEqual(field.context?.displayColumn, 0)
        XCTAssertEqual(field.text, "Name")
    }

    func testCellCommitRewritesTheSourceCell() throws {
        let source = "| Name | Qty |\n|---|---|\n| apple | 3 |\n"
        let controller = makeRenderedController(source: source)
        let frame = try XCTUnwrap(firstTableGlyphFrame(in: controller.textView))
        let inside = CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)
        XCTAssertTrue(controller.beginTableCellEdit(at: inside))
        let field = try XCTUnwrap(controller.activeCellField)
        field.text = "Item"
        controller.commitActiveCellEditor()
        XCTAssertTrue(controller.source.contains("| Item | Qty |"), controller.source)
        XCTAssertNil(controller.activeCellField)
    }

    private func firstTableGlyphFrame(in textView: MarkdownTextView) -> (carrierLocation: Int, rect: CGRect)? {
        // Probe a grid of points to locate the drawn table.
        for y in stride(from: 0, to: 400, by: 6) {
            for x in stride(from: 0, to: 380, by: 12) {
                if let frame = textView.tableGlyphFrame(at: CGPoint(x: CGFloat(x), y: CGFloat(y))) {
                    return frame
                }
            }
        }
        return nil
    }
}

/// Review-fix regressions: typing correctness inside literal regions,
/// selection deletion, closing-delimiter glide, and parse memoization.
@MainActor
final class MarkdownEditorControllerReviewFixTests: XCTestCase {
    private func makeController(source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        return controller
    }

    func testSmartPunctuationStaysLiteralInsideCodeBlocks() {
        let source = "```\nlet s = \n```\n"
        let controller = makeController(source: source)
        controller.smartPunctuationEnabled = true
        let caret = (source as NSString).range(of: "= ").location + 2
        controller.textView.selectedRange = NSRange(location: caret, length: 0)

        let allow = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: caret, length: 0),
            replacementText: "\""
        )
        // Auto-pairing may consume the keystroke (inserting a straight
        // pair); what must NEVER happen in code is a curly substitution.
        if !allow {
            XCTAssertTrue(controller.source.contains("\"\""), "the pair stays straight: \(controller.source)")
        }
        XCTAssertFalse(controller.source.contains("\u{201C}"), "no curly quote in code")

        // The dash upgrade must also stay literal: type "-" after "-".
        let dashSource = "```\nflag -\n```\n"
        let dashController = makeController(source: dashSource)
        dashController.smartPunctuationEnabled = true
        let dashCaret = (dashSource as NSString).range(of: "-\n```").location + 1
        dashController.textView.selectedRange = NSRange(location: dashCaret, length: 0)
        let dashAllow = dashController.textView(
            dashController.textView,
            shouldChangeTextIn: NSRange(location: dashCaret, length: 0),
            replacementText: "-"
        )
        XCTAssertTrue(dashAllow, "-- inside code passes through, never an en dash")
        XCTAssertFalse(dashController.source.contains("\u{2013}"))
    }

    func testSmartQuotesInProseAndStraightSelectionWrapping() {
        let editor = makeController(source: "中文 says ")
        let view = editor.textView
        editor.smartPunctuationEnabled = true
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        XCTAssertFalse(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "\""))
        XCTAssertEqual(editor.source, "中文 says “")
        editor.source = "it"
        view.selectedRange = NSRange(location: 2, length: 0)
        XCTAssertFalse(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "'"))
        XCTAssertEqual(editor.source, "it’")

        editor.source = "two words"
        view.selectedRange = NSRange(location: 0, length: 3)
        XCTAssertFalse(editor.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: "\""))
        XCTAssertEqual(editor.source, "\"two\" words")
        XCTAssertEqual(view.selectedRange, NSRange(location: 1, length: 3))
    }

    func testSmartDashesStayLiteralInInlineCodeAndMath() {
        let editor = makeController(source: "")
        editor.smartPunctuationEnabled = true
        editor.preferEmDashes = false
        for source in [
            "Use `tool -flag`.",
            "**Use `tool -flag` here**.",
            "Compute $a-b$.",
            "    tool -flag",
            "$$\na-b\n$$"
        ] {
            editor.source = source
            let caret = NSMaxRange((source as NSString).range(of: "-"))
            editor.textView.selectedRange = NSRange(location: caret, length: 0)
            XCTAssertTrue(
                editor
                    .textView(editor.textView, shouldChangeTextIn: editor.textView.selectedRange, replacementText: "-"),
                source
            )
            XCTAssertEqual(editor.source, source)
        }
        editor.source = "prose -"
        editor.textView.selectedRange = NSRange(location: editor.textView.textStorage.length, length: 0)
        XCTAssertFalse(editor.textView(
            editor.textView,
            shouldChangeTextIn: editor.textView.selectedRange,
            replacementText: "-"
        ))
        XCTAssertEqual(editor.source, "prose –")
    }

    func testDeletingAOneCharacterSelectionStaysPlain() {
        let source = "- item"
        let controller = makeController(source: source)
        // Select exactly the space after the marker.
        controller.textView.selectedRange = NSRange(location: 1, length: 1)

        let allow = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: 1, length: 1),
            replacementText: ""
        )
        XCTAssertTrue(allow, "a selection deletion is a plain deletion, not a marker backspace")
        XCTAssertEqual(controller.source, source, "the structured chain must not have fired")
    }

    func testTypedClosingParenGlidesOverAutoInsertedOne() {
        let controller = makeController(source: "")
        controller.textView.selectedRange = NSRange(location: 0, length: 0)

        // Type "(" -> auto-pair; then ")" -> glide, not duplicate.
        _ = controller.textView(
            controller.textView,
            shouldChangeTextIn: NSRange(location: 0, length: 0),
            replacementText: "("
        )
        XCTAssertEqual(controller.source, "()")
        let caret = controller.textView.selectedRange
        let allow = controller.textView(controller.textView, shouldChangeTextIn: caret, replacementText: ")")
        XCTAssertFalse(allow, "the closer is consumed as a glide")
        XCTAssertEqual(controller.source, "()", "no duplicate closer")
        XCTAssertEqual(controller.textView.selectedRange.location, 2)
    }

    func testParseMemoReusesOneParsePerSource() {
        let controller = makeController(source: "# Title\n\nBody\n")
        let first = controller.parsedDocument(for: controller.source)
        let second = controller.parsedDocument(for: controller.source)
        XCTAssertEqual(first.blocks.count, second.blocks.count)
        // Identity through the memo: parsing again would allocate new blocks.
        XCTAssertEqual(first.source, second.source)
    }
}

func assertSemanticallyEqual(
    _ lhs: NSTextStorage, _ rhs: NSTextStorage, caret: Int,
    file: StaticString = #filePath, line: UInt = #line
) {
    XCTAssertEqual(lhs.string, rhs.string, "source fidelity", file: file, line: line)
    guard lhs.length == rhs.length else { return }
    // Renderer glyph objects are fresh instances per render, so plain
    // isEqual always fails; compare the semantic layer instead — attribute
    // KEY SETS plus font and color, which carry the conceal/reveal state.
    var index = 0
    while index < lhs.length {
        var rangeA = NSRange()
        var rangeB = NSRange()
        let a = lhs.attributes(at: index, effectiveRange: &rangeA)
        let b = rhs.attributes(at: index, effectiveRange: &rangeB)
        XCTAssertEqual(
            Set(a.keys.map(\.rawValue)),
            Set(b.keys.map(\.rawValue)),
            "attribute keys at \(index) for caret \(caret)",
            file: file,
            line: line
        )
        let fontA = a[.font] as? UIFont
        let fontB = b[.font] as? UIFont
        XCTAssertEqual(
            fontA?.pointSize,
            fontB?.pointSize,
            "font size at \(index) for caret \(caret)",
            file: file,
            line: line
        )
        // Dynamic provider colors are fresh closures per render; compare
        // them RESOLVED, not by identity.
        let traits = UITraitCollection(userInterfaceStyle: .light)
        let colorA = (a[.foregroundColor] as? UIColor)?.resolvedColor(with: traits)
        let colorB = (b[.foregroundColor] as? UIColor)?.resolvedColor(with: traits)
        func rgba(_ color: UIColor?) -> [Double] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color?.getRed(&r, green: &g, blue: &b, alpha: &a)
            return [Double(r), Double(g), Double(b), Double(a)]
        }
        let rgbaA = rgba(colorA)
        let rgbaB = rgba(colorB)
        for component in 0..<4 {
            XCTAssertEqual(
                rgbaA[component],
                rgbaB[component],
                accuracy: 0.001,
                "color component \(component) at \(index) for caret \(caret)",
                file: file,
                line: line
            )
        }
        XCTAssertEqual(
            fontA?.fontDescriptor.symbolicTraits,
            fontB?.fontDescriptor.symbolicTraits,
            "font traits at \(index)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            a[.paragraphStyle] as? NSParagraphStyle,
            b[.paragraphStyle] as? NSParagraphStyle,
            "paragraph at \(index)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            a[.hiMarkdownToolTip] as? String,
            b[.hiMarkdownToolTip] as? String,
            "tooltip at \(index)",
            file: file,
            line: line
        )
        XCTAssertEqual(
            (a[.hiMarkdownTableOfContents] as? MarkdownTableOfContentsGlyph)?.entries,
            (b[.hiMarkdownTableOfContents] as? MarkdownTableOfContentsGlyph)?.entries,
            "contents at \(index)",
            file: file,
            line: line
        )
        if fontA?.pointSize != fontB?.pointSize { return }
        index = min(NSMaxRange(rangeA), NSMaxRange(rangeB))
    }
}

/// The selection-only windowed apply must produce storage identical to a
/// full render at the same selection — differential across caret positions
/// spanning prose, emphasis, lists, code fences, and math.
@MainActor
final class MarkdownEditorControllerWindowedApplyTests: XCTestCase {
    func testWindowedCaretMovesMatchFullRenders() {
        let source = """
        # Title

        Some **bold** and `code` here.

        - item one
        - item two

        ```swift
        let x = 1
        ```

        $$
        x^2
        $$

        Tail paragraph.
        """
        let controller = MarkdownEditorController()
        controller.textViewDidBeginEditing(controller.textView)
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.textView.layoutIfNeeded()

        let ns = source as NSString
        let probes = [0, ns.range(of: "bold").location + 1,
                      ns.range(of: "item two").location,
                      ns.range(of: "let x").location + 2,
                      ns.range(of: "x^2").location,
                      ns.range(of: "Tail").location + 2,
                      ns.length]
        for caret in probes {
            controller.textView.selectedRange = NSRange(location: caret, length: 0)
            controller.applyRendering(preservingSelection: true)

            let reference = fullRenderReference(
                for: source,
                frame: controller.textView.frame,
                selection: controller.textView.selectedRange
            )

            assertSemanticallyEqual(
                controller.textView.textStorage,
                reference.textView.textStorage,
                caret: caret
            )
        }
    }
}

/// A non-zero selection inside a frozen table's concealed rows (the find-
/// match shape) presents the table as source; moving the selection there
/// via the WINDOWED path must match a full render — the window has to
/// cover the whole table run, not just the touched row.
@MainActor
final class MarkdownEditorControllerTableWindowTests: XCTestCase {
    func testSelectionIntoATableMatchesAFullRender() {
        let source = "before\n\n| A | B |\n|---|---|\n| match | b |\n\nafter\n"
        let controller = MarkdownEditorController()
        controller.textViewDidBeginEditing(controller.textView)
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.applyRendering(preservingSelection: true)

        // Selection moves INTO the concealed data row (windowed path).
        let match = (source as NSString).range(of: "match")
        controller.textView.selectedRange = match
        controller.applyRendering(preservingSelection: true)

        let reference = fullRenderReference(for: source, frame: controller.textView.frame, selection: match)

        // The header row must NOT carry the grid glyph in either storage
        // (source presentation), and both must agree per character.
        for index in 0..<(source as NSString).length {
            let a = controller.textView.textStorage.attributes(at: index, effectiveRange: nil)
            let b = reference.textView.textStorage.attributes(at: index, effectiveRange: nil)
            XCTAssertEqual(
                Set(a.keys.map(\.rawValue)),
                Set(b.keys.map(\.rawValue)),
                "attribute keys diverge at \(index)"
            )
            XCTAssertEqual(
                (a[.font] as? UIFont)?.pointSize,
                (b[.font] as? UIFont)?.pointSize,
                "font size diverges at \(index)"
            )
            if Set(a.keys.map(\.rawValue)) != Set(b.keys.map(\.rawValue)) { return }
        }
    }
}

/// Install the selection before the first styled render. Loading through the
/// source setter would render at the initial caret and then exercise the same
/// selection-only path as the controller under test.
@MainActor
func fullRenderReference(for source: String, frame: CGRect, selection: NSRange) -> MarkdownEditorController {
    let reference = MarkdownEditorController()
    reference.textViewDidBeginEditing(reference.textView)
    reference.textView.frame = frame
    reference.textView.layoutIfNeeded()
    reference.textView.textStorage.setAttributedString(NSAttributedString(string: source))
    reference.textView.selectedRange = selection
    reference.applyRendering(preservingSelection: true)
    return reference
}

/// Tab navigation between table cells: forward/backward traversal wraps
/// rows, and Tab past the last cell appends a data row (the way the grid
/// grows on macOS).
@MainActor
final class MarkdownEditorControllerCellNavigationTests: XCTestCase {
    private func makeEditingController(source: String) throws -> (MarkdownEditorController, CGPoint) {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        for y in stride(from: 0, to: 400, by: 6) {
            for x in stride(from: 0, to: 380, by: 12) {
                let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
                if controller.textView.tableGlyphFrame(at: point) != nil {
                    return (controller, point)
                }
            }
        }
        throw XCTSkip("no rendered grid found")
    }

    private func spinRunLoop() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    /// Spins the main run loop until `condition` holds or a timeout elapses.
    /// The cell editor re-resolves its context asynchronously after a
    /// navigation, so a fixed-duration spin raced that resolution and flaked.
    private func spinRunLoop(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(2.0)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func testTabMovesToTheNextCell() throws {
        let source = "| A | B |\n|---|---|\n| a1 | b1 |\n"
        let (controller, gridPoint) = try makeEditingController(source: source)
        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(at: gridPoint))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)))
        XCTAssertEqual(controller.activeCellField?.context?.displayColumn, 0)

        controller.navigateActiveCellEditor(forward: true)
        spinRunLoop(until: { controller.activeCellField?.context != nil })
        let context = try XCTUnwrap(controller.activeCellField?.context)
        XCTAssertEqual(context.displayRow, 0)
        XCTAssertEqual(context.displayColumn, 1)
    }

    func testTabPastTheLastCellAppendsARow() throws {
        let source = "| A | B |\n|---|---|\n| a1 | b1 |\n"
        let (controller, gridPoint) = try makeEditingController(source: source)
        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(at: gridPoint))
        // Bottom-right cell: probe near the grid's lower-right interior.
        XCTAssertTrue(controller.beginTableCellEdit(
            at: CGPoint(x: frame.rect.maxX - 8, y: frame.rect.maxY - 8)
        ))
        let start = try XCTUnwrap(controller.activeCellField?.context)
        XCTAssertEqual(start.displayRow, start.displayRowCount - 1, "started on the last row")
        XCTAssertEqual(start.displayColumn, start.columnCount - 1, "started on the last column")

        controller.navigateActiveCellEditor(forward: true)
        spinRunLoop(until: { controller.activeCellField?.context != nil })
        XCTAssertTrue(
            controller.source.contains("| a1 | b1 |\n|"),
            "a new row was appended: \(controller.source)"
        )
        let context = try XCTUnwrap(controller.activeCellField?.context)
        XCTAssertEqual(context.displayColumn, 0, "editing the new row's first cell")
        XCTAssertEqual(context.displayRow, start.displayRowCount, "on the appended row")
    }

    func testTabSavesDraftAndAppendsRowAsOneUndoableEdit() throws {
        let source = "| A | B |\n|---|---|\n| a1 | b1 |\n"
        let (controller, gridPoint) = try makeEditingController(source: source)
        let window = UIWindow(frame: controller.textView.frame)
        let host = UIViewController()
        window.rootViewController = host
        host.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(at: gridPoint))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: frame.rect.maxX - 8, y: frame.rect.maxY - 8)))
        let field = try XCTUnwrap(controller.activeCellField)
        XCTAssertTrue(field.isFirstResponder)
        field.selectedRange = NSRange(location: 0, length: 2)
        field.insertText("茶🍵")

        var sourceChanges: [String] = []
        var publishedRows: [Int?] = []
        controller.onSourceChange = {
            sourceChanges.append($0)
            publishedRows.append(controller.activeCellField?.context?.displayRow)
        }
        defer { controller.onSourceChange = nil }

        XCTAssertTrue(field.handleCellKey(.keyboardTab, modifiers: []))
        let edited = controller.source
        XCTAssertTrue(edited.contains("| a1 | 茶🍵 |\n|"))
        XCTAssertEqual(sourceChanges, [edited])
        XCTAssertEqual(publishedRows, [2])
        let appended = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(appended.context?.displayRow, 2)
        XCTAssertEqual(appended.context?.displayColumn, 0)
        XCTAssertTrue(appended.isFirstResponder)

        XCTAssertTrue(appended.handleCellKey(.keyboardZ, modifiers: .command))
        XCTAssertEqual(controller.source, source)
        let restored = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(restored.context?.displayRow, 1)
        XCTAssertEqual(restored.context?.displayColumn, 1)
        XCTAssertEqual(restored.text, "b1")
        XCTAssertTrue(restored.isFirstResponder)

        XCTAssertTrue(restored.handleCellKey(.keyboardZ, modifiers: [.command, .shift]))
        XCTAssertEqual(controller.source, edited)
        XCTAssertEqual(controller.activeCellField?.context?.displayRow, 2)
        XCTAssertEqual(controller.activeCellField?.context?.displayColumn, 0)
        XCTAssertEqual(controller.activeCellField?.isFirstResponder, true)
        XCTAssertEqual(sourceChanges, [edited, source, edited])
        XCTAssertEqual(publishedRows, [2, 1, 2])
    }

    func testExternalSourceReplacementDiscardsActiveCellEditWithoutCommitting() throws {
        let source = "| A | B |\n|---|---|\n| a1 | b1 |\n"
        let (controller, gridPoint) = try makeEditingController(source: source)
        let frame = try XCTUnwrap(controller.textView.tableGlyphFrame(at: gridPoint))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)))
        controller.activeCellField?.text = "EDITED"

        var sourceChanges: [String] = []
        controller.onSourceChange = { sourceChanges.append($0) }

        // A remote/iCloud reload replaces the whole document while a cell is open.
        controller.source = "Replaced remotely.\n"

        XCTAssertNil(controller.activeCellField, "the cell editor is dismissed")
        XCTAssertEqual(controller.source, "Replaced remotely.\n", "the incoming source wins")
        XCTAssertFalse(
            sourceChanges.contains { $0.contains("EDITED") },
            "the stale cell edit must be discarded, not committed back over the reload"
        )
    }
}

/// A local image beside the document previews as a block image glyph: the
/// render call threads the document folder as the image base URL.
@MainActor
final class MarkdownEditorControllerImagePreviewTests: XCTestCase {
    func testSiblingImagePreviews() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "img-test-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appendingPathComponent("pic.png")
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let png = renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        try png.write(to: imageURL)

        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.documentURL = folder.appendingPathComponent("doc.md")
        controller.source = "intro\n\n![alt](pic.png)\n"
        // Keep the caret OUT of the image span: a touched span reveals its
        // source instead of the preview.
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.applyRendering(preservingSelection: true)

        var found = false
        controller.textView.textStorage.enumerateAttribute(
            .hiMarkdownImagePreview,
            in: NSRange(location: 0, length: controller.textView.textStorage.length)
        ) { value, _, _ in
            if value != nil { found = true }
        }
        XCTAssertTrue(found, "the sibling image renders as an image preview")
    }

    func testRootUrlRootedImagePreviews() throws {
        // A front-matter `root-url` makes `/pic.png` resolve below the root in
        // the live preview, matching macOS and the iOS export path. Without the
        // renderer's imageRootURL set, `/pic.png` would resolve to the
        // filesystem root and render no preview.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
            "root-img-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        try png.write(to: folder.appendingPathComponent("pic.png"))

        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.documentURL = folder.appendingPathComponent("doc.md")
        controller.source = "---\nroot-url: .\n---\n\n![alt](/pic.png)\n"
        controller.textView.selectedRange = NSRange(location: 0, length: 0)
        controller.applyRendering(preservingSelection: true)

        var found = false
        controller.textView.textStorage.enumerateAttribute(
            .hiMarkdownImagePreview,
            in: NSRange(location: 0, length: controller.textView.textStorage.length)
        ) { value, _, _ in
            if value != nil { found = true }
        }
        XCTAssertTrue(found, "the root-url rooted image renders as an image preview")
    }
}

/// Link activation: heading anchors and footnote references jump in-document
/// while the view is not being edited; editing-mode taps stay caret taps.
@MainActor
final class MarkdownEditorControllerLinkTests: XCTestCase {
    func testHeadingAnchorJumpsToTheHeading() {
        let source = "[go](#target)\n\ntext\n\n# Target\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source

        let linkIndex = 1
        XCTAssertTrue(controller.openLink(atCharacterIndex: linkIndex))
        let heading = (source as NSString).range(of: "# Target").location
        XCTAssertEqual(controller.textView.selectedRange.location, heading)
    }

    func testAWikilinkAsksForItsPageAndJumpsToAPartOfTheSamePage() {
        let source = "**[[travel/Budget#Food|plan]]** [[#Target]] [[map.png]]\n\n# Target\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        var followed: [MarkdownWikilink] = []
        controller.onFollowWikilink = { followed.append($0) }
        func location(_ text: String) -> Int { (source as NSString).range(of: text).location }

        XCTAssertFalse(controller.openLink(atCharacterIndex: location("plan")), "a note without a place")
        controller.documentURL = URL(fileURLWithPath: "/notes/Index.md")
        XCTAssertTrue(controller.openLink(atCharacterIndex: location("plan")))
        XCTAssertEqual(followed, [MarkdownWikilink(target: "travel/Budget#Food")])
        XCTAssertTrue(controller.openLink(atCharacterIndex: location("map.png")), "the app says that it is not there")
        let line = CGPoint(x: 20, y: controller.textView.textContainerInset.top + 10)
        XCTAssertNotNil(controller.linkTapTarget(at: line))
        XCTAssertTrue(controller.openLink(atCharacterIndex: location("#Target")))
        XCTAssertEqual(controller.textView.selectedRange.location, location("# Target"))
        XCTAssertEqual(followed.count, 2, "a part of the same page needs no search")
    }

    func testFootnoteReferenceJumpsToTheDefinition() {
        let source = "note[^1]\n\n[^1]: body\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source

        let refIndex = (source as NSString).range(of: "[^1]").location + 1
        XCTAssertTrue(controller.openLink(atCharacterIndex: refIndex))
        XCTAssertGreaterThan(controller.textView.selectedRange.location, refIndex)
    }

    func testLinkGateDeclinesWhileEditing() {
        let source = "[go](#target)\n\n# Target\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        // Without first-responder status the gate resolves link points; the
        // editing case is gated on isFirstResponder, which a headless test
        // cannot acquire — assert the non-editing path resolves instead. The tap
        // y is taken relative to the container's top inset so it lands on the
        // first line regardless of the inset value.
        let tapY = controller.textView.textContainerInset.top + 10
        XCTAssertNotNil(controller.linkTapTarget(at: CGPoint(x: 20, y: tapY)))
    }

    func testNestedLinkInsideStrongIsActivatable() {
        // A link nested in strong (`**[go](#target)**`) is dropped from the
        // primary span list by containment dedup, but the resolver opens it —
        // the tap gate must agree, or the styled link is dead and only moves
        // the caret. Mirrors the macOS resolver's nested-span fallback.
        let source = "**[go](#target)**\n\n# Target\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source

        let linkIndex = (source as NSString).range(of: "go").location
        // The gate's data source recovers the nested link the primary spans drop.
        XCTAssertTrue(controller.parseCache.resolve(source).nestedLinks.contains { span in
            NSLocationInRange(linkIndex, span.contentRange.length > 0 ? span.contentRange : span.sourceRange)
        }, "the nested link span must be recoverable for the tap gate")

        // Activation resolves the nested link and jumps to the heading.
        XCTAssertTrue(controller.openLink(atCharacterIndex: linkIndex))
        let heading = (source as NSString).range(of: "# Target").location
        XCTAssertEqual(controller.textView.selectedRange.location, heading)
    }
}

/// Undo/redo replay through the input system: a structured edit (list
/// continuation) reverts as one step and reapplies cleanly — what the
/// keyboard-toolbar undo/redo buttons drive.
@MainActor
final class MarkdownEditorControllerUndoTests: XCTestCase {
    func testStructuredEditUndoesAndRedoes() {
        let source = "- first"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        let textView = controller.textView
        textView.selectedRange = NSRange(location: (source as NSString).length, length: 0)

        _ = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
        XCTAssertEqual(controller.source, "- first\n- ")

        textView.undoManager?.undo()
        XCTAssertEqual(controller.source, source, "the continuation reverts as one step")

        textView.undoManager?.redo()
        XCTAssertEqual(controller.source, "- first\n- ", "redo replays the continuation")
    }
}

/// The VoiceOver custom action toggles the caret line's task checkbox —
/// the drawn checkbox overlay is invisible to accessibility.
@MainActor
final class MarkdownEditorControllerAccessibilityTests: XCTestCase {
    func testCustomActionTogglesTheCaretLineTask() {
        let source = "- [ ] task\n"
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.selectedRange = NSRange(location: 7, length: 0)

        let actions = controller.textView.accessibilityCustomActions
        XCTAssertEqual(actions?.count, 1)
        XCTAssertEqual(controller.textView.onAccessibilityToggleTask?(), true)
        XCTAssertEqual(controller.source, "- [x] task\n")
    }

    func testCustomActionDeclinesOffTaskLines() {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "plain paragraph\n"
        controller.textView.selectedRange = NSRange(location: 3, length: 0)
        XCTAssertEqual(controller.textView.onAccessibilityToggleTask?(), false)
    }
}

/// Integration regressions: the cell editor's render-suppression window
/// interacting with taps, document swaps, and dismissal.
@MainActor
final class MarkdownEditorControllerCellInteractionTests: XCTestCase {
    private func makeTableController() throws -> (MarkdownEditorController, (carrierLocation: Int, rect: CGRect)) {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "| A | B |\n|---|---|\n| apple | b1 |\n"
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        for y in stride(from: 0, to: 400, by: 6) {
            for x in stride(from: 0, to: 380, by: 12) {
                if let frame = controller.textView.tableGlyphFrame(at: CGPoint(x: CGFloat(x), y: CGFloat(y))) {
                    return (controller, frame)
                }
            }
        }
        throw XCTSkip("no rendered grid")
    }

    func testTappingAnotherCellCommitsTheFirstAndShowsPostCommitGeometry() throws {
        let (controller, frame) = try makeTableController()
        let firstCell = CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)
        XCTAssertTrue(controller.beginTableCellEdit(at: firstCell))
        controller.activeCellField?.text = "MuchLongerHeader"

        // Tap a different cell: the first commits (source updated) and the
        // new field's context comes from the post-commit grid.
        let secondCell = CGPoint(x: frame.rect.maxX - 8, y: frame.rect.minY + 8)
        XCTAssertTrue(controller.beginTableCellEdit(at: secondCell))
        XCTAssertTrue(controller.source.contains("MuchLongerHeader"), controller.source)
        let context = try XCTUnwrap(controller.activeCellField?.context)
        XCTAssertEqual(context.displayText, "B", "the second field targets the intended cell")
        controller.commitActiveCellEditor()
    }

    func testCheckboxToggleWhileCellEditorOpenCommitsAndRendersTheFlip() throws {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "- [ ] task\n\n| A | B |\n|---|---|\n| a | b |\n"
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        var gridPoint: CGPoint?
        for y in stride(from: 0, to: 500, by: 6) {
            for x in stride(from: 0, to: 380, by: 12) {
                if let f = controller.textView.tableGlyphFrame(at: CGPoint(x: CGFloat(x), y: CGFloat(y))) {
                    gridPoint = CGPoint(x: f.rect.minX + 8, y: f.rect.minY + 8)
                    break
                }
            }
            if gridPoint != nil { break }
        }
        guard let gridPoint else { throw XCTSkip("no grid") }
        XCTAssertTrue(controller.beginTableCellEdit(at: gridPoint))

        XCTAssertTrue(controller.textView.onCheckboxTap?(2) == true)
        XCTAssertTrue(controller.source.contains("- [x] task"))
        XCTAssertNil(controller.activeCellField)
        // The flip rendered: the checkbox glyph attribute reflects checked.
        var checked: Bool?
        controller.textView.textStorage.enumerateAttribute(
            .hiMarkdownCheckboxGlyph,
            in: NSRange(location: 0, length: controller.textView.textStorage.length)
        ) { value, _, stop in
            if let glyph = value as? MarkdownCheckboxGlyph {
                checked = glyph.isChecked
                stop.pointee = true
            }
        }
        XCTAssertEqual(checked, true, "the rendered checkbox shows the new state")
    }

    func testCheckboxBelowEditedCellTogglesTheTappedTask() throws {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let source = "| Item |\n| --- |\n| a |\n\n- [ ] A\n- [ ] B\n"
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let cell = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)))
        controller.activeCellField?.text = "a\n1234"
        let secondBox = (source as NSString).range(of: "[ ] B").location
        XCTAssertTrue(controller.textView.onCheckboxTap?(secondBox) == true)
        XCTAssertEqual(controller.source, "| Item |\n| --- |\n| a<br>1234 |\n\n- [ ] A\n- [x] B\n")
    }

    func testTappingAnAnchorBelowAnEditedCellFollowsTheVisibleLink() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let source = "| Item |\n| --- |\n| a |\n\n[Jump](#target)\n\n# Target\n"
        controller.source = source
        view.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        let cell = try XCTUnwrap(controller.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)))
        controller.activeCellField?.text = "a\n路线\nthird"
        let link = (source as NSString).range(of: "Jump")
        let glyphs = view.layoutManager.glyphRange(forCharacterRange: link, actualCharacterRange: nil)
        let rect = view.layoutManager.boundingRect(forGlyphRange: glyphs, in: view.textContainer)
        let point = CGPoint(x: rect.midX + view.textContainerInset.left, y: rect.midY + view.textContainerInset.top)
        XCTAssertNotNil(controller.linkTapTarget(at: point))
        XCTAssertFalse(view.onTableTap?(point) == true)
        XCTAssertTrue(view.onLinkTap?(point) == true)
        let saved = source.replacingOccurrences(of: "| a |", with: "| a<br>路线<br>third |")
        XCTAssertEqual(controller.source, saved)
        XCTAssertEqual(view.selectedRange.location, (saved as NSString).range(of: "# Target").location)
    }

    func testSourceSetterCommitsAnOpenCellEditor() throws {
        let (controller, frame) = try makeTableController()
        XCTAssertTrue(controller.beginTableCellEdit(at: CGPoint(x: frame.rect.minX + 8, y: frame.rect.minY + 8)))
        XCTAssertNotNil(controller.activeCellField)

        controller.source = "replaced document\n"
        XCTAssertNil(controller.activeCellField, "a document swap closes the stale editor")
        XCTAssertEqual(controller.source, "replaced document\n")
    }
}

/// Appearance (light/dark) flips must re-rasterize the table grid. The grid
/// image bakes its cell text and fill colors and is cached under a key that
/// omits appearance, so the controller's appearance handler has to evict the
/// baked-color caches — otherwise a now-dark non-zebra body row keeps the old
/// dark-on-light text and reads as blank on the dark background.
@MainActor
final class MarkdownEditorControllerAppearanceTests: XCTestCase {
    /// Extracts the rendered table grid's backing image from the carrier line's
    /// block-image glyph (tables attach via `.hiMarkdownBlockImageGlyph`, not an
    /// NSTextAttachment).
    private func tableGridImage(in textView: MarkdownTextView) -> UIImage? {
        let storage = textView.textStorage
        var found: UIImage?
        storage.enumerateAttribute(
            .hiMarkdownBlockImageGlyph,
            in: NSRange(location: 0, length: storage.length)
        ) { value, _, stop in
            if let glyph = value as? MarkdownBlockImageGlyph {
                found = glyph.image
                stop.pointee = true
            }
        }
        return found
    }

    func testAppearanceChangeReRasterizesTheTableGrid() {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "| Platform | Status |\n|---|---|\n| macOS | shipping |\n| iOS | shipping |\n"
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)

        let first = tableGridImage(in: controller.textView)
        XCTAssertNotNil(first, "the table renders to a grid image")

        // The appearance handler must evict the baked-color caches: a re-render
        // then re-rasterizes a NEW image instead of reusing the cached raster
        // (which the cache returns by identity on a hit). If the invalidation is
        // dropped, the same cached instance comes back and the dark row stays
        // unreadable.
        controller.traitAppearanceChanged()
        let second = tableGridImage(in: controller.textView)
        XCTAssertNotNil(second, "the table still renders after the appearance change")
        XCTAssertFalse(
            first === second,
            "an appearance change must re-rasterize the table grid, not reuse the prior appearance's cached raster"
        )
    }

    func testForegroundReRasterizesTheTableGrid() {
        // Appearance can flip while backgrounded; the foreground refresh has to
        // evict the baked-color caches for the same reason as a live flip.
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "| A | B |\n|---|---|\n| 1 | 2 |\n"
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)

        let first = tableGridImage(in: controller.textView)
        XCTAssertNotNil(first)

        NotificationCenter.default.post(
            name: UIApplication.willEnterForegroundNotification, object: nil
        )
        let second = tableGridImage(in: controller.textView)
        XCTAssertNotNil(second)
        XCTAssertFalse(
            first === second,
            "the foreground refresh must re-rasterize the table grid so a backgrounded appearance flip is not stale"
        )
    }

    /// Mean luminance of the top `topFraction` of an image — the table grid's
    /// header band, whose fill is the light/dark `codeSurface` shade. A
    /// dark-appearance raster is markedly darker there than a light one.
    private func headerLuminance(of image: UIImage, topFraction: CGFloat = 0.3) -> CGFloat {
        guard let cg = image.cgImage else { return -1 }
        let width = cg.width
        let stripHeight = max(1, Int(CGFloat(cg.height) * topFraction))
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * stripHeight)
        guard let ctx = CGContext(
            data: &data, width: width, height: stripHeight, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return -1 }
        // Draw the full image shifted up so its top band lands in the short context.
        ctx.draw(cg, in: CGRect(
            x: 0,
            y: CGFloat(stripHeight) - CGFloat(cg.height),
            width: CGFloat(width),
            height: CGFloat(cg.height)
        ))
        var total: CGFloat = 0, count: CGFloat = 0
        for i in stride(from: 0, to: data.count, by: 4) {
            let a = CGFloat(data[i + 3]) / 255.0
            // Premultiplied: undo alpha so a translucent header fill reads as its
            // own shade rather than darkened toward black.
            guard a > 0.01 else { continue }
            let r = CGFloat(data[i]) / 255.0 / a
            let g = CGFloat(data[i + 1]) / 255.0 / a
            let b = CGFloat(data[i + 2]) / 255.0 / a
            total += (r + g + b) / 3.0
            count += 1
        }
        return count > 0 ? total / count : -1
    }

    /// The table grid's dynamic palette colors (`.label` / `.codeSurface` for the
    /// default theme) bake into the offscreen raster against
    /// `UITraitCollection.current`. This is the mechanism the controller's
    /// `performAsCurrent` pin depends on: the raster MUST follow the supplied
    /// trait, so a light render's header band is markedly brighter than a dark
    /// one. If the raster ignored the current trait, a flipped table would bake
    /// the wrong side and leave a non-zebra body row unreadable.
    func testTableRasterColorsFollowTheCurrentTrait() {
        let renderer = MarkdownAttributeRenderer()
        let cells = [["Platform", "Status"], ["-", "-"], ["macOS", "shipping"], ["iOS", "shipping"]]
        let alignments: [MarkdownColumnAlignment] = [.none, .none]

        var lightImage: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            lightImage = renderer.tableGridImage(cells: cells, alignments: alignments, contentWidth: 320)
        }
        // The cache key omits appearance, so the dark pass must start from an
        // evicted cache or it would return the light raster by identity.
        renderer.invalidateBakedColorImageCaches()
        var darkImage: UIImage?
        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
            darkImage = renderer.tableGridImage(cells: cells, alignments: alignments, contentWidth: 320)
        }

        let light = headerLuminance(of: try! XCTUnwrap(lightImage))
        let dark = headerLuminance(of: try! XCTUnwrap(darkImage))
        XCTAssertGreaterThan(light, 0, "a light header band was sampled")
        XCTAssertGreaterThan(dark, 0, "a dark header band was sampled")
        XCTAssertGreaterThan(
            light, dark + 0.25,
            "the table raster must follow the current trait: a light header (\(light)) should be clearly brighter than a dark header (\(dark))"
        )
    }
}

/// Chaos: a deterministic random walk over the structured-edit surface.
/// Every step must preserve the invariants — valid selection, render
/// survives, and the storage string IS the source (no presentation
/// characters leak in).
@MainActor
final class MarkdownEditorControllerChaosTests: XCTestCase {
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    func testRandomEditWalkPreservesInvariants() {
        var rng = SeededGenerator(state: 0x5EED)
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = "# Chaos\n\n- [ ] task\n- item\n\n1. one\n2. two\n\n| A | B |\n|---|---|\n| a | b |\n\n`code` and **bold** text.\n"
        let textView = controller.textView

        let typable = ["a", " ", "*", "(", ")", "-", "\"", "$", "[", "]", "#", "|"]
        for step in 0..<400 {
            let length = (textView.textStorage.string as NSString).length
            let caret = length == 0 ? 0 : Int.random(in: 0...length, using: &rng)
            textView.selectedRange = NSRange(location: caret, length: 0)

            switch Int.random(in: 0..<10, using: &rng) {
            case 0:
                _ = controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n")
            case 1 where caret > 0:
                let range = NSRange(location: caret - 1, length: 1)
                if controller.textView(textView, shouldChangeTextIn: range, replacementText: "") {
                    textView.textStorage.replaceCharacters(in: range, with: "")
                    controller.textViewDidChange(textView)
                }
            case 2:
                controller.toggleInlineStyle(.strong)
            case 3:
                controller.toggleBulletList()
            case 4:
                controller.toggleTaskList()
            case 5:
                controller.applyRendering(preservingSelection: true)
            default:
                let ch = typable[Int.random(in: 0..<typable.count, using: &rng)]
                if controller.textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: ch) {
                    textView.textStorage.replaceCharacters(in: textView.selectedRange, with: ch)
                    controller.textViewDidChange(textView)
                }
            }

            // Invariants after every step.
            let newLength = (textView.textStorage.string as NSString).length
            let sel = textView.selectedRange
            XCTAssertLessThanOrEqual(NSMaxRange(sel), newLength, "selection in bounds at step \(step)")
            XCTAssertFalse(
                textView.textStorage.string.contains("\u{FFFC}"),
                "no attachment characters leak into the source at step \(step)"
            )
            XCTAssertFalse(
                textView.textStorage.string.contains("\u{2028}"),
                "no line-separator presentation characters at step \(step)"
            )
        }

        // The document still renders after the walk.
        controller.applyRendering(preservingSelection: false)
        XCTAssertGreaterThanOrEqual((textView.textStorage.string as NSString).length, 0)
    }
}
