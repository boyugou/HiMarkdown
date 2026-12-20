import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Return in the rendered surface creates a paragraph break (a blank line) in a
/// plain paragraph or heading, so one press starts a new paragraph like a
/// WYSIWYG editor — while lists/blockquotes/code/math keep their own Return
/// handling and source mode stays literal.
@MainActor
final class MarkdownParagraphBreakReturnTests: XCTestCase {
    func testParagraphBreakReturnEditInsertsBlankLine() throws {
        let edit = try XCTUnwrap(MarkdownBlockEditor.paragraphBreakReturnEdit(
            text: "abc", selectedRange: NSRange(location: 3, length: 0)
        ))
        XCTAssertEqual(edit.replacementString, "\n\n")
        XCTAssertEqual(edit.replacementRange, NSRange(location: 3, length: 0))
        XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: 5, length: 0))
    }

    private func renderedEditor(_ source: String) -> MarkdownTextViewContainer {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.container.textView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        return editor.container
    }

    private func pressReturn(_ container: MarkdownTextViewContainer, at location: Int) -> Bool {
        container.textView.setSelectedRange(NSRange(location: location, length: 0))
        return container.handleReturnCommand(selectedRange: NSRange(location: location, length: 0))
    }

    private func caretRect(in editor: MarkdownTextViewFocusedEditor, at index: Int) -> NSRect {
        editor.container.forceVisibleTextLayout()
        let view = editor.container.textView
        let rect = view.firstRect(forCharacterRange: NSRange(location: index, length: 0), actualRange: nil)
        return view.convert(editor.window.convertFromScreen(rect), from: nil)
    }

    func testEmptyParagraphCaretStaysOnTheSameLineWhenTypingBegins() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        var document = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { document }, set: { document = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        editor.window.orderFront(nil)
        defer { editor.window.orderOut(nil) }
        editor.window.layoutIfNeeded()
        let source = Array(repeating: "12312332", count: 9).joined(separator: "\n\n")
        container.updateText(source)
        view.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let initial = caretRect(in: editor, at: view.selectedRange().location)
        view.insertNewline(nil)
        XCTAssertEqual(view.string, source + "\n\n")
        let empty = caretRect(in: editor, at: view.selectedRange().location)
        XCTAssertGreaterThan(empty.minY, initial.minY)
        let origin = container.scrollView.contentView.bounds.origin
        view.insertText("7", replacementRange: view.selectedRange())
        let immediate = caretRect(in: editor, at: view.selectedRange().location)
        container.applyMarkdownRendering(preservingSelection: true)
        let typed = caretRect(in: editor, at: view.selectedRange().location)
        XCTAssertEqual(empty.minY, immediate.minY, accuracy: 1)
        XCTAssertEqual(empty.minY, typed.minY, accuracy: 1)
        XCTAssertEqual(empty.height, typed.height, accuracy: 1)
        XCTAssertEqual(origin.y, container.scrollView.contentView.bounds.minY, accuracy: 1)
        XCTAssertEqual(view.string, source + "\n\n7")
    }

    func testTypingOnLastSourceLineKeepsItsViewportPosition() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        editor.window.orderFront(nil)
        defer { editor.window.orderOut(nil) }
        editor.window.layoutIfNeeded()
        container.sourceCodeMode = true
        let source = String(repeating: "1234567890\n", count: 101)
        container.updateText(source)
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        view.scrollRangeToVisible(view.selectedRange())
        editor.window.displayIfNeeded()
        let index = view.selectedRange().location
        let empty = caretRect(in: editor, at: index)
        let offset = container.scrollView.contentView.bounds.minY
        XCTAssertGreaterThan(offset, 0)
        view.insertText("A", replacementRange: view.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)
        editor.window.displayIfNeeded()
        let typed = caretRect(in: editor, at: index)
        XCTAssertEqual(empty.minX, typed.minX, accuracy: 1)
        XCTAssertEqual(empty.minY, typed.minY, accuracy: 1)
        XCTAssertEqual(empty.height, typed.height, accuracy: 1)
        XCTAssertEqual(container.scrollView.contentView.bounds.minY, offset, accuracy: 1)
    }

    func testFirstSourceCharacterStartsWhereTheEmptyCaretWas() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        editor.window.layoutIfNeeded()
        container.sourceCodeMode = true
        let empty = caretRect(in: editor, at: 0)
        for character in ["a", "中"] {
            view.insertText(character, replacementRange: view.selectedRange())
            let immediate = caretRect(in: editor, at: 0)
            container.applyMarkdownRendering(preservingSelection: true)
            let styled = caretRect(in: editor, at: 0)
            for rect in [immediate, styled] {
                XCTAssertEqual(empty.minX, rect.minX, accuracy: 1)
                XCTAssertEqual(empty.minY, rect.minY, accuracy: 1)
                XCTAssertEqual(empty.height, rect.height, accuracy: 1)
            }
            view.selectAll(nil)
            view.deleteBackward(nil)
            XCTAssertEqual(view.string, "")
            XCTAssertEqual(caretRect(in: editor, at: 0), empty)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(caretRect(in: editor, at: 0), empty)
        }
    }

    func testStartingSourceCompositionKeepsTheEmptyCaretPosition() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        editor.window.layoutIfNeeded()
        editor.container.sourceCodeMode = true
        let empty = caretRect(in: editor, at: 0)
        view.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: view.selectedRange()
        )
        editor.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(caretRect(in: editor, at: 0), empty)
        view.insertText("你", replacementRange: view.markedRange())
        editor.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.string, "你")
        XCTAssertEqual(caretRect(in: editor, at: 0), empty)
    }

    func testReturnInParagraphCreatesParagraphBreak() {
        let container = renderedEditor("First paragraph.")
        XCTAssertTrue(pressReturn(container, at: 16))
        XCTAssertEqual(container.textView.string, "First paragraph.\n\n")
    }

    func testReturnSplitsExistingFormattingAndKeepsTypingInsideTheNewRun() throws {
        let examples = [
            ("Keep the **bright lamp** near the bag.", "lamp", "Keep the **bright**\n\n**lamp** near the bag."),
            (
                "Read the [trail map](<https://example.org/map> \"Survey map\") before leaving.",
                "map",
                "Read the [trail](<https://example.org/map> \"Survey map\")\n\n[map](<https://example.org/map> \"Survey map\") before leaving."
            ),
            (
                "Use [**field notes**](notes.md) today.\r\n",
                "notes",
                "Use [**field**](notes.md)\r\n\r\n[**notes**](notes.md) today.\r\n"
            ),
            (
                "Keep the **bright\r\nlamp** near the bag.\r\n",
                "lamp",
                "Keep the **bright**\r\n\r\n**lamp** near the bag.\r\n"
            ),
            (
                "Keep the **bright\u{00A0}lamp** near the bag.",
                "lamp",
                "Keep the **bright**\n\n**lamp** near the bag."
            ),
            (
                "Use **folder\\name** here.",
                "name",
                "Use **folder\\\\**\n\n**name** here."
            ),
            (
                "Read [trail map][] today.\n\n[trail map]: /map \"Survey\"",
                "map",
                "Read [trail][trail map]\n\n[map][trail map] today.\n\n[trail map]: /map \"Survey\""
            ),
            (
                "Read **[trail map][guide]** today.\n\n[guide]: /map \"Survey\"",
                "map",
                "Read **[trail][guide]**\n\n**[map][guide]** today.\n\n[guide]: /map \"Survey\""
            )
        ]
        let editor = makeMarkdownTextViewFocusedEditor()
        let view = editor.container.textView
        var published = ""
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { published }, set: { published = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        for (source, right, expected) in examples {
            published = source
            editor.container.updateText(source)
            let caret = (source as NSString).range(of: right).location
            view.setSelectedRange(NSRange(location: caret, length: 0))
            view.insertNewline(nil)

            XCTAssertEqual(published, expected)
            let newLine = try XCTUnwrap(
                expected.components(separatedBy: .newlines)
                    .first { $0.hasPrefix("[") || $0.hasPrefix("**") }
            )
            let word = try XCTUnwrap(newLine.range(of: right))
            let start = (expected as NSString).range(of: newLine).location
            let position = start + newLine[..<word.lowerBound].utf16.count
            XCTAssertEqual(view.selectedRange(), NSRange(location: position, length: 0))
            view.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(
                published,
                (expected as NSString).replacingCharacters(in: NSRange(location: position, length: 0), with: "X")
            )
        }
    }

    func testReturnAcrossTwoFormatsKeepsTheUnselectedTextAndRestoresSelectionOnUndo() throws {
        let source = "Keep **bright lamp** beside [trail map](/map)."
        let expected = "Keep **bright**\n\n[map](/map)."
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        var published = source
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { published }, set: { published = $0 }))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.container.updateText(source)
        let ns = source as NSString
        let start = NSMaxRange(ns.range(of: "bright"))
        let end = ns.range(of: "map").location
        let selection = NSRange(location: start, length: end - start)
        view.setSelectedRange(selection)

        view.insertNewline(nil)
        XCTAssertEqual(published, expected)
        let caret = NSRange(location: (expected as NSString).range(of: "map").location, length: 0)
        XCTAssertEqual(view.selectedRange(), caret)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(published, source)
        XCTAssertEqual(view.selectedRange(), selection)
        undo.redo()
        XCTAssertEqual(published, expected)
        XCTAssertEqual(view.selectedRange(), caret)
    }

    func testReturnReadsFormattingFromTheCurrentSourceBeforeTheDebouncedRender() {
        let container = renderedEditor("Keep the **bright lamp* near the bag.")
        let view = container.textView
        let closer = NSMaxRange((view.string as NSString).range(of: "lamp*"))
        // Finish the span without advancing the editor's last paint.
        container.sourceTextStorage.replaceCharacters(in: NSRange(location: closer, length: 0), with: "*")
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)
        let caret = (view.string as NSString).range(of: "lamp").location
        XCTAssertTrue(pressReturn(container, at: caret))
        XCTAssertEqual(view.string, "Keep the **bright**\n\n**lamp** near the bag.")
    }

    func testReturnLeavesIndivisibleLinkSyntaxIntact() {
        for (source, probe, expected) in [
            ("Visit <https://example.org/path> today.", "path", "Visit <https://example.org/path>\n\ntoday."),
            ("See [trail [map] notes](notes.md).", "map", "See [trail [map] notes](notes.md)\n\n.")
        ] {
            let container = renderedEditor(source)
            let caret = (source as NSString).range(of: probe).location
            XCTAssertTrue(pressReturn(container, at: caret))
            XCTAssertEqual(container.textView.string, expected)
        }
    }

    func testTextInputReturnKeepsInlineFormattingAndRevealsTheNewLine() {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let coordinator = MarkdownEditorCoordinator(text: .constant(""))
        view.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        host.window.setContentSize(NSSize(width: 650, height: 195))
        host.window.layoutIfNeeded()
        let intro = String(repeating: "Earlier text.\n\n", count: 18)
        let outro = String(repeating: "\n\nLater text.", count: 18)
        let source = intro + "See [trail map](/map)." + outro
        container.updateText(source)
        container.finalizeDeferredWidthTracking()
        container.ensureFullDocumentLayout()
        let selection = NSRange(location: (source as NSString).range(of: "map").location, length: 0)
        view.setSelectedRange(selection)
        container.applyMarkdownRendering(preservingSelection: true)
        let oldCaret = caretRect(in: host, at: selection.location)
        let clip = container.scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: oldCaret.maxY + 3 - clip.bounds.height))
        container.scrollView.reflectScrolledClipView(clip)
        XCTAssertTrue(clip.bounds.intersects(oldCaret))

        view.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))

        let expected = intro + "See [trail](/map)\n\n[map](/map)." + outro
        XCTAssertEqual(view.string, expected)
        let selectionRect = caretRect(in: host, at: view.selectedRange().location)
        XCTAssertTrue(clip.bounds.intersects(selectionRect))
    }

    func testReturnAfterHeadingCreatesParagraphNotHeading() {
        let container = renderedEditor("# Title")
        XCTAssertTrue(pressReturn(container, at: 7))
        XCTAssertEqual(container.textView.string, "# Title\n\n")
    }

    func testReturnInListStillContinuesTheList() {
        let container = renderedEditor("- item")
        XCTAssertTrue(pressReturn(container, at: 6))
        // List continuation inserts a new marker, not a blank paragraph break.
        XCTAssertEqual(container.textView.string, "- item\n- ")
    }

    func testReturnInSourceModeDoesNotParagraphBreak() {
        let container = renderedEditor("First paragraph.")
        container.sourceCodeMode = true
        // The paragraph-break path must not fire in source mode; the caller then
        // falls back to the literal single newline.
        XCTAssertFalse(pressReturn(container, at: 16))
        XCTAssertEqual(container.textView.string, "First paragraph.", "no edit applied by the markdown return path")
    }

    func testReturnInsideCodeFenceDoesNotParagraphBreak() {
        // A fenced block emits both an inner paragraph for its content and a
        // wrapping fencedCodeBlock; the wrapping container must win so Return in
        // code stays a literal newline rather than a paragraph break.
        let container = renderedEditor("```\n123\n```")
        let caret = (container.textView.string as NSString).range(of: "123").location + 3
        XCTAssertFalse(
            pressReturn(container, at: caret),
            "code-fence content must not expand to a paragraph break"
        )
    }

    func testReturnInsideTableDoesNotParagraphBreak() {
        let container = renderedEditor("| A | B |\n| --- | --- |\n| 1 | 2 |")
        let caret = (container.textView.string as NSString).range(of: "1").location
        XCTAssertFalse(
            pressReturn(container, at: caret),
            "a table row must not expand to a paragraph break"
        )
    }

    func testReturnAfterPipeRowBeforeSeparatorDoesNotParagraphBreak() {
        // A header row typed before its separator exists is still a lone pipe
        // line that parses as a paragraph. The paragraph-break Return must not
        // fire — otherwise a blank line lands between the header and the
        // separator the user is about to type, and the table never forms.
        let container = renderedEditor("| Name | Score |")
        let caret = (container.textView.string as NSString).length
        XCTAssertFalse(
            pressReturn(container, at: caret),
            "a pipe row keeps the default single newline so the table can form"
        )
    }

    func testHandTypingAContiguousTableParsesAsATable() {
        // End-to-end: typing a header, separator, and data row each followed by a
        // single newline must leave contiguous rows that parse as a table rather
        // than blank-line-separated paragraphs.
        let container = renderedEditor("")
        let lines = ["| Name | Score |", "| --- | --- |", "| Alpha | 10 |"]
        for line in lines {
            let end = (container.textView.string as NSString).length
            container.textView.setSelectedRange(NSRange(location: end, length: 0))
            container.textView.insertText(line, replacementRange: NSRange(location: end, length: 0))
            let afterLine = (container.textView.string as NSString).length
            // When the markdown Return path declines (returns false), AppKit's
            // NSTextView inserts a plain single newline; mimic that fallback so
            // the simulation matches real typing.
            if !pressReturn(container, at: afterLine) {
                container.textView.insertText("\n", replacementRange: NSRange(location: afterLine, length: 0))
            }
        }
        XCTAssertFalse(
            container.textView.string.contains("\n\n"),
            "rows stay contiguous with no blank-line paragraph breaks"
        )
        let blocks = MarkdownParser().parse(container.textView.string).blocks
        let hasTableRows = blocks.contains {
            switch $0
                .kind { case .tableHeaderRow, .tableSeparatorRow, .tableDataRow: return true; default: return false }
        }
        XCTAssertTrue(hasTableRows, "the hand-typed rows parse as a table")
    }
}
