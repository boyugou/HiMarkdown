import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownClipboardIntegrationTests: XCTestCase {
    @MainActor
    func testCopyWritesRawMarkdownSourceForConcealedMarkup() {
        UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey)
        let container = MarkdownTextViewContainer()
        let source = "A **strong** word"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: (source as NSString).length))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.copy(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), source)
    }

    @MainActor
    func testCopyOfDiscontiguousSelectionSeparatesFragmentsWithNewline() {
        // A raw Cmd-C of two disjoint ranges must not run them together; the
        // fragments are newline-separated, matching the copy-as-plain-text path.
        UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey)
        let container = MarkdownTextViewContainer()
        let source = "foo X bar"
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: (source as NSString).range(of: "foo")),
            NSValue(range: (source as NSString).range(of: "bar"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.copy(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "foo\nbar")
    }

    @MainActor
    func testCopyCanDefaultToRenderedPlainText() {
        UserDefaults.standard.set(true, forKey: EditorPreferences.copyPlainTextByDefaultKey)
        defer { UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey) }

        let container = MarkdownTextViewContainer()
        let source = "A **strong** word"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: (source as NSString).length))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.copy(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "A strong word")
        XCTAssertEqual(container.textView.string, source)
    }

    @MainActor
    func testEmptySelectionLineCopyRespectsRenderedPlainTextDefault() {
        UserDefaults.standard.set(true, forKey: EditorPreferences.copyPlainTextByDefaultKey)
        defer { UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey) }

        let container = MarkdownTextViewContainer()
        let source = "A **strong** line\nNext"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 3, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.copy(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "A strong line\n")
        XCTAssertEqual(container.textView.string, source)
    }

    @MainActor
    func testCutWritesRawMarkdownSourceAndDeletesSelection() {
        UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey)
        let container = MarkdownTextViewContainer()
        let source = "A **strong** word remains"
        container.updateText(source)
        let selectedRange = (source as NSString).range(of: "**strong**")
        container.textView.setSelectedRange(selectedRange)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.cut(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "**strong**")
        XCTAssertEqual(container.textView.string, "A  word remains")
    }

    @MainActor
    func testCutKeepsRawMarkdownSourceWhenCopyPlainTextDefaultIsEnabled() {
        UserDefaults.standard.set(true, forKey: EditorPreferences.copyPlainTextByDefaultKey)
        defer { UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey) }

        let container = MarkdownTextViewContainer()
        let source = "A **strong** word remains"
        container.updateText(source)
        let selectedRange = (source as NSString).range(of: "**strong**")
        container.textView.setSelectedRange(selectedRange)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.cut(nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "**strong**")
        XCTAssertEqual(container.textView.string, "A  word remains")
    }

    @MainActor
    func testCutDeletionParticipatesInNativeUndoRedo() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "A **strong** word remains"
        container.updateText(source)
        let selectedRange = (source as NSString).range(of: "**strong**")
        container.textView.setSelectedRange(selectedRange)

        container.textView.cut(nil)
        XCTAssertEqual(container.textView.string, "A  word remains")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, source)

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "A  word remains")
    }

    @MainActor
    func testCutMultipleSelectionsRestoresWithSingleUndo() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Cut **one** and *two*."
        container.updateText(source)
        let originalSelection = [
            NSValue(range: (source as NSString).range(of: "**one**")),
            NSValue(range: (source as NSString).range(of: "*two*"))
        ]
        container.textView.selectedRanges = originalSelection

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        container.textView.cut(nil)

        // Disjoint cut fragments are newline-separated on the pasteboard (not run
        // together as `**one***two*`, which loses the boundary).
        XCTAssertEqual(pasteboard.string(forType: .string), "**one**\n*two*")
        XCTAssertEqual(container.textView.string, "Cut  and .")

        for _ in 0..<3 {
            container.textView.undoManager?.undo()
            container.applyMarkdownRendering(preservingSelection: true)

            XCTAssertEqual(container.textView.string, source)
            XCTAssertEqual(container.textView.selectedRanges, originalSelection)

            container.textView.undoManager?.redo()
            container.applyMarkdownRendering(preservingSelection: true)

            XCTAssertEqual(container.textView.string, "Cut  and .")
            XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 4, length: 0))
        }
    }

    @MainActor
    func testCopyAsPlainTextUsesAllSelectedRanges() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Copy **one** and *two*."
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: (source as NSString).range(of: "**one**")),
            NSValue(range: (source as NSString).range(of: "*two*"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        NotificationCenter.default.post(name: .copyHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "one\ntwo")
    }

    @MainActor
    func testLongPasteRevealsFinalCaretInSourceAndFormattedViews() throws {
        let pasted = (1...35).map { "Pasted paragraph \($0)" }.joined(separator: "\n\n")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(pasted, forType: .string)
        for sourceMode in [false, true] {
            for initial in ["", "Start\n\nEnd"] {
                let editor = makeFocusedEditor()
                let container = editor.container
                let view = container.textView
                var source = initial
                let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
                view.delegate = coordinator
                defer { withExtendedLifetime(coordinator) {} }
                container.sourceCodeMode = sourceMode
                editor.window.layoutIfNeeded()
                container.updateText(initial)
                let insertion = initial.isEmpty ? 0 : 7
                view.setSelectedRange(NSRange(location: insertion, length: 0))
                XCTAssertTrue(container.pastePlainText(from: pasteboard))
                container.applyMarkdownRendering(preservingSelection: true)
                editor.window.layoutIfNeeded()

                let caret = view.selectedRange()
                XCTAssertEqual(caret, NSRange(location: insertion + pasted.utf16.count, length: 0))
                let manager = try XCTUnwrap(view.layoutManager)
                manager.ensureLayout(for: try XCTUnwrap(view.textContainer))
                let glyph = manager.glyphIndexForCharacter(at: caret.location - 1)
                let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let caretY = view.textContainerOrigin.y + line.midY
                XCTAssertEqual(
                    source,
                    (initial as NSString).replacingCharacters(in: NSRange(location: insertion, length: 0), with: pasted)
                )
                XCTAssertGreaterThan(caretY, container.bounds.height)
                XCTAssertGreaterThan(
                    view.visibleRect.minY,
                    0,
                    "source mode \(sourceMode), insertion \(insertion), viewport \(view.visibleRect), caret \(caretY)"
                )
                XCTAssertGreaterThan(line.height, 0)
                XCTAssertGreaterThanOrEqual(caretY, view.visibleRect.minY)
                XCTAssertLessThanOrEqual(
                    caretY,
                    view.visibleRect.maxY,
                    "source mode \(sourceMode), insertion \(insertion), viewport \(view.visibleRect)"
                )
            }
        }
    }

    @MainActor
    func testDeferredPasteRevealDoesNotScrollAnotherTabWithIdenticalText() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.installDocumentSession(UUID())
        editor.window.layoutIfNeeded()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString(String(repeating: "paragraph\n\n", count: 35), forType: .string)
        XCTAssertTrue(container.pastePlainText(from: pasteboard))
        container.installDocumentSession(UUID())
        container.scrollView.contentView.scroll(to: .zero)
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(container.scrollView.contentView.bounds.minY, 0, accuracy: 1)
    }

    @MainActor
    func testPastePlainTextDistributesCRLFLinesAcrossSelections() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let source = "X Y"
        container.updateText(source)
        // Two non-empty selections: "X" and "Y".
        container.textView.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 1)),
            NSValue(range: NSRange(location: 2, length: 1)),
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("AAA\r\nBBB", forType: .string)

        XCTAssertTrue(container.pastePlainText(from: pasteboard))
        // One CRLF-separated line per selection. A CharacterSet.newlines split
        // miscounts "\r\n" as two lines, so the count won't match the selections
        // and the whole blob would be pasted into each instead.
        XCTAssertEqual(container.textView.string, "AAA BBB")
    }

    @MainActor
    func testPastingASingleNewlineInAListInsertsItLiterally() {
        // A pasted "\n" must insert exactly that newline. The change delegate
        // treats a lone "\n" as Return for IME-committed input, which used to
        // turn this paste into a list-marker continuation ("- foo\n- ").
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("- foo")
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("\n", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "- foo\n")
    }

    @MainActor
    func testPasteConvertingHTMLInsertsMarkdownFromHTMLFlavor() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("<p>Some <strong>bold</strong> text</p>", forType: .html)
        pasteboard.setString("Some bold text", forType: .string)

        XCTAssertTrue(container.pasteFormattedText())
        XCTAssertEqual(container.textView.string, "Some **bold** text")
    }

    @MainActor
    func testHTMLOnlyDocumentPastesItsBlockStructureInTheVisualEditor() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let expected = """
        # Field report

        **Bold run** and *italic run* and [the map](https://example.com/report).

        - First stop
        - Second stop

        > Meet at the pier.
        """
        let html = """
        <html><head><title>Copied page</title></head><body>
        <h1>Field report</h1>
        <p><strong>Bold run</strong> and <em>italic run</em> and <a href="https://example.com/report">the map</a>.</p>
        <ul>
          <li>First stop</li>
          <li>Second stop</li>
        </ul>
        <blockquote>Meet at the pier.</blockquote>
        </body></html>
        """
        for markup in [
            html,
            html.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.joined()
        ] {
            editor.container.updateText("")
            pasteboard.clearContents()
            pasteboard.setString(markup, forType: .html)
            XCTAssertTrue(editor.container.textView.pasteMarkdown(from: pasteboard))
            XCTAssertEqual(editor.container.textView.string, expected)
        }
    }

    @MainActor
    func testPasteOfWebTablePrefersHTMLOverDegradedTSV() {
        // A web table on the clipboard carries both an HTML <table> (with bold
        // and column alignment) and a degraded plain TSV flavor. The TSV path
        // would win on order alone and lose the formatting and alignment, so the
        // paste chain must route through HTML→Markdown when the HTML has a table.
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(
            "<table><tr><th style=\"text-align:right\">Name</th><th>Age</th></tr>"
                + "<tr><td><strong>Al</strong></td><td>30</td></tr></table>",
            forType: .html
        )
        pasteboard.setString("Name\tAge\nAl\t30", forType: .string)

        container.textView.paste(nil)

        // Bold and the right-alignment marker survive only via the HTML path; the
        // TSV path would emit a plain `| --- |` separator and drop the `**`.
        XCTAssertTrue(container.textView.string.contains("**Al**"), container.textView.string)
        XCTAssertTrue(container.textView.string.contains("---:"), container.textView.string)
    }

    @MainActor
    func testPasteOfSpreadsheetTSVWithoutHTMLTableStillBuildsTable() {
        // A spreadsheet selection writes TSV but no HTML <table>; the TSV→table
        // path must still apply (the HTML preference is gated on a real <table>).
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("<!-- <table> --><p>Flattened</p>", forType: .html)
        pasteboard.setString("Name\tAge\nAl\t30", forType: .string)

        container.textView.paste(nil)

        XCTAssertTrue(container.textView.string.contains("| Name | Age |"), container.textView.string)
        XCTAssertTrue(container.textView.string.contains("| Al | 30 |"), container.textView.string)
    }

    @MainActor
    func testTabularPasteUsesDocumentLineEndingsAtStartOfFirstLineAndInTableBody() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("Before\r\nAfter")
        container.textView.setSelectedRange(NSRange(location: 2, length: 0))
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("A\tB\nC\tD", forType: .string)
        container.textView.paste(nil)
        XCTAssertEqual(container.textView.string, "Be\r\n| A | B |\r\n| --- | --- |\r\n| C | D |\r\n\r\nfore\r\nAfter")
    }

    @MainActor
    func testNativePasteLeavesTabIndentedCodeAndAnInlineCodeDestinationLiteral() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let pasteboard = NSPasteboard.general
        for (source, location, pasted) in [("", 0, "func f() {\n\twork()\n}"), ("Use `abc`.", 6, "A\tB\n1\t2")] {
            container.updateText(source)
            container.textView.setSelectedRange(NSRange(location: location, length: 0))
            pasteboard.clearContents()
            pasteboard.setString(pasted, forType: .string)
            container.textView.paste(nil)
            XCTAssertEqual(
                container.textView.string,
                (source as NSString).replacingCharacters(in: NSRange(location: location, length: 0), with: pasted)
            )
        }
    }

    @MainActor
    func testNativeTypedTabularFlavorCanPasteASingleRowWithEmptyFirstColumn() {
        let container = makeFocusedEditor().container
        container.updateText("")
        let board = NSPasteboard.general
        board.clearContents()
        board.setString("\tB\tC", forType: .tabularText)
        container.textView.paste(nil)
        XCTAssertEqual(container.textView.string, "|  | B | C |\n| --- | --- | --- |\n")
    }

    @MainActor
    func testOnlyCompleteCopiedRowsAdvertiseTheSpreadsheetFlavor() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let source = "Notes\n\nA|B\n---|---\n一|two\n\nAfter"
        let board = NSPasteboard.general
        for (token, typed) in [("一|two", true), ("一|two\n", true), ("two", false),
                               ("一|two\n\nAfter", false), ("A|B\n---|---\n一|two", true)] {
            container.updateText(source)
            container.textView.setSelectedRange((source as NSString).range(of: token))
            container.copyAsPlainText()
            XCTAssertEqual(board.types?.contains(.tabularText), typed, token)
        }
        container.textView.setSelectedRange((source as NSString).range(of: "一|two"))
        container.copyAsPlainText()
        container.updateText("")
        container.textView.paste(nil)
        XCTAssertEqual(container.textView.string, "| 一 | two |\n| --- | --- |\n")
    }

    @MainActor
    func testNativeTSVPasteAtMultipleSelectionsDistributesRowsInOneUndoStep() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("X and Y")
        container.textView.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 1)),
            NSValue(range: NSRange(location: 6, length: 1))
        ]
        let board = NSPasteboard.general
        board.clearContents()
        board.setString("one\ttwo\nthree\tfour", forType: .string)
        container.textView.paste(nil)
        XCTAssertEqual(container.textView.string, "one\ttwo and three\tfour")
        container.textView.undoManager?.undo()
        XCTAssertEqual(container.textView.string, "X and Y")
    }

    @MainActor
    func testTabularPasteStripsInvisibleControlCharacters() {
        // Table paste reaches apply() directly, so it must run the same control-
        // character sanitizer as the plain/HTML paths: a cell carrying an ESC or
        // NUL byte (common from PDF/terminal/web copies) must not land verbatim
        // in the source.
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("")
        container.textView.setSelectedRange(NSRange(location: 0, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("Na\u{001B}me\tA\u{0000}ge\nAl\t30", forType: .string)

        XCTAssertTrue(container.pasteFormattedText(from: pasteboard))

        let source = container.textView.string
        XCTAssertFalse(
            source.unicodeScalars.contains { $0.value == 0x1B || $0.value == 0x00 },
            "no ESC/NUL survives the table paste: \(source.debugDescription)"
        )
        XCTAssertTrue(source.contains("| Name | Age |"), source)
    }

    @MainActor
    func testTabularPasteMidParagraphGetsSeparatingNewlines() {
        // Pasting a table with the caret mid-line must not glue the header row
        // onto the preceding text (which would stop the block parsing) and must
        // close the block with a blank line before the following text.
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("Intro text after")
        // Caret after "Intro" (mid-paragraph), before " text after".
        container.textView.setSelectedRange(NSRange(location: 5, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("A\tB\n1\t2", forType: .string)

        XCTAssertTrue(container.pasteFormattedText(from: pasteboard))

        let result = container.textView.string
        // A line break separates the preceding text from the header row.
        XCTAssertTrue(result.contains("Intro\n| A | B |"), result)
        // A blank line closes the block before the trailing text.
        XCTAssertTrue(result.contains("| 1 | 2 |\n\n text after"), result)
    }

    @MainActor
    func testPasteIntoOpenCellEditorSanitizesToSingleCell() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("| A | B |\n| --- | --- |\n| 1 | 2 |")

        let field = MarkdownTableCellField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
        let context = TableCellEditContext(
            carrierLocation: 0,
            sourceRow: 0,
            column: 0,
            displayRow: 0,
            columnCount: 2,
            displayRowCount: 2,
            cellFrame: NSRect(x: 0, y: 0, width: 80, height: 20),
            initialText: "",
            cellScale: 1,
            isHeader: false,
            alignment: .left
        )
        field.configure(host: container.textView, context: context)
        container.textView.addSubview(field)
        editor.window.makeFirstResponder(field)
        XCTAssertNotNil(container.textView.activeTableCellField, "precondition: a cell editor is active")

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("x\ty\nz | w", forType: .string)

        XCTAssertTrue(container.pasteSanitizedIntoCell(field, from: pasteboard))

        let value = field.currentEditor()?.string ?? field.stringValue
        XCTAssertEqual(value, "x\ty\nz | w")
    }

    @MainActor
    func testPasteConvertingHTMLReturnsFalseWithoutHTMLFlavor() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.updateText("")

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("plain only", forType: .string)

        XCTAssertFalse(container.pasteFormattedText())
    }

    @MainActor
    func testPasteConvertingHTMLReturnsFalseInsideCodeBlock() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let source = "```\ncode here\n```"
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        // Place the caret inside the fenced block's content line.
        container.textView.setSelectedRange((source as NSString).range(of: "code here"))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("<p>Some <strong>bold</strong> text</p>", forType: .html)
        pasteboard.setString("Some bold text", forType: .string)

        // HTML is not converted inside code; the caller falls back to plain text.
        XCTAssertFalse(container.pasteFormattedText())
        XCTAssertEqual(container.textView.string, source)
    }

    func testPlainTextPreservesTheLiteralBodyOfFencesAndCodeSpans() {
        let body = "    # **literal** :rocket:\r\n| a | b |\r\n```\r\n  [x](url)"
        let markdown = "````md\r\n" + body + "\r\n````\r\n\r\nAfter ``use `x` and **stars** :rocket:``."
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: markdown),
            body + "\r\n\r\nAfter use `x` and **stars** :rocket:."
        )
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "~~~md\n  ## keep\n- **open**"),
            "  ## keep\n- **open**"
        )
    }

    func testPlainTextCopiesBorderlessAndHeaderlessTablesWithTheirRealColumns() {
        let note = "A pipe | in prose\r\n\r\n姓名|Note|Status\r\n:---|---|---:\r\n𠀀👩🏽‍💻| a\\|b |**OK**\r\nShort|\r\n"
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: note),
            "A pipe | in prose\r\n\r\n姓名\tNote\tStatus\r\n𠀀👩🏽‍💻\ta|b\tOK\r\nShort\t\t\r\n"
        )
        XCTAssertEqual(MarkdownClipboardCommands.plainText(from: "---|---\none|two\n---|---"), "one\ttwo\n---\t---")
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "| A | B |\n| --- | --- |\n| **first | second** |"),
            "A\tB\n**first\tsecond**"
        )
    }

    @MainActor
    func testPlainCopyUsesDocumentContextForCodeTableRowsAndSeparateSelections() {
        let editor = makeFocusedEditor()
        let view = editor.container.textView
        let literal = "  # **literal** :rocket:"
        let source = "```md\n" + literal + "\n```\n\nName|Status\n---|---\n𠀀|**OK**\n\nLast"
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let ns = source as NSString
        let codeRange = ns.range(of: literal)
        let rowRange = ns.range(of: "𠀀|**OK**")
        view.selectedRanges = [NSValue(range: codeRange), NSValue(range: rowRange)]
        editor.container.copyAsPlainText()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), literal + "\n𠀀\tOK")
        UserDefaults.standard.set(true, forKey: EditorPreferences.copyPlainTextByDefaultKey)
        defer { UserDefaults.standard.removeObject(forKey: EditorPreferences.copyPlainTextByDefaultKey) }
        view.copy(nil)
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), literal + "\n𠀀\tOK")
        view.setSelectedRange(NSRange(location: codeRange.location + 6, length: 0))
        view.copy(nil)
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), literal + "\n")
        view.setSelectedRange(rowRange)
        editor.container.copyAsHTML()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "𠀀\tOK")
    }

    @MainActor
    func testQuotedTablesAndFencesUseTheSurroundingQuoteWhenCopied() {
        let quoted = "> > # 标题\r\n> > - **item**\r\n>\r\n> A|B\r\n> ---|---\r\n> 一|**二**\r\n>\r\n> ```\r\n> > **literal** :rocket:\r\n> ```"
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: quoted),
            "标题\r\nitem\r\n\r\nA\tB\r\n一\t二\r\n\r\n> **literal** :rocket:"
        )
        let editor = makeFocusedEditor()
        editor.container.updateText(quoted)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let ns = quoted as NSString
        let selected = [ns.range(of: "> 一|**二**"), ns.range(of: "> **literal** :rocket:")]
        XCTAssertEqual(editor.container.textView.plainCopyText(for: selected), "一\t二\n> **literal** :rocket:")
    }

    @MainActor
    func testPlainCopyUsesNewTextBeforeRenderingAndCurrentSyntaxPreferences() {
        let container = MarkdownTextViewContainer()
        container.updateText("# Old tab")
        let source = "~~~md\n  **code**\n~~~\n\n==highlight=="
        container.updateTextAwaitingFirstLayout(source)
        let literal = (source as NSString).range(of: "  **code**")
        XCTAssertEqual(container.textView.plainCopyText(for: [literal]), "  **code**")
        let mark = (source as NSString).range(of: "==highlight==")
        XCTAssertEqual(container.textView.plainCopyText(for: [mark]), "highlight")
        container.syntaxOptions.highlight = false
        XCTAssertEqual(container.textView.plainCopyText(for: [mark]), "==highlight==")
    }

    @MainActor
    func testPlainTableCopyAndNativePasteRoundTripCellBoundaries() throws {
        let editor = makeFocusedEditor()
        let container = editor.container
        let source = "Name|Note|Status\n---|---|---\n👩🏽‍💻|a\\|b|**完成**\nEmpty||"
        container.updateText(source)
        container.textView.setSelectedRange(NSRange(location: 0, length: source.utf16.count))
        container.copyAsPlainText()
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "Name\tNote\tStatus\n👩🏽‍💻\ta|b\t完成\nEmpty\t\t")
        container.updateText("")
        container.textView.paste(nil)
        let table = try XCTUnwrap(MarkdownTableEditor.parseTableBlock(
            text: container.textView.string,
            cursorLocation: 0
        ))
        XCTAssertEqual(table.cells.first, ["Name", "Note", "Status"])
        XCTAssertEqual(table.cells[2].map(MarkdownTableModel.displayText(forSourceCell:)), ["👩🏽‍💻", "a|b", "完成"])
        XCTAssertEqual(table.cells.last, ["Empty", "", ""])
    }

    @MainActor
    func testWrappedEmphasisCopiesWithoutItsDelimitersFromEitherLine() {
        let source = "**First line\nsecond line**\n\n`**literal\ncode**`"
        let view = MarkdownTextViewContainer()
        view.updateText(source)
        let selected = (source as NSString).range(of: "second line**")
        XCTAssertEqual(view.textView.plainCopyText(for: [selected]), "second line")
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: source),
            "First line\nsecond line\n\n**literal\ncode**"
        )
    }

    func testRenderedPlainCopyBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let fixture = String(
            repeating: "Ordinary paragraph with 中文 and 👩🏽‍💻.\n\nA sentence with **bold** and `literal`.\n\n",
            count: 250
        )
        let expected = String(
            repeating: "Ordinary paragraph with 中文 and 👩🏽‍💻.\n\nA sentence with bold and literal.\n\n",
            count: 250
        )
        XCTAssertEqual(MarkdownClipboardCommands.plainText(from: fixture), expected)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric(), XCTCPUMetric()], options: options) {
            XCTAssertFalse(MarkdownClipboardCommands.plainText(from: fixture).isEmpty)
        }
    }

    @MainActor
    func testCopySelectionAtEndOfRenderedDocumentBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let editor = makeFocusedEditor()
        let text = String(repeating: "中英混排 👩🏽‍💻 with **bold** and `code`.\n\n", count: 1_500)
            + "Name|Status\n---|---\n末行|**OK**"
        editor.container.updateText(text)
        editor.container.textView.setSelectedRange((text as NSString).range(of: "末行|**OK**"))
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric()], options: options) {
            editor.container.copyAsPlainText()
        }
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "末行\tOK")
    }

    func testPlainTextConvertsPipeTableToTabSeparatedRows() {
        let source = """
        | Name | Age |
        |------|----:|
        | **Al** | 30 |
        | Bo | 25 |
        """
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: source),
            "Name\tAge\nAl\t30\nBo\t25"
        )
    }

    func testPlainTextLeavesProseContainingPipesUntouched() {
        // A line that doesn't begin and end with `|` is not a table row.
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "Prose with a | pipe."),
            "Prose with a | pipe."
        )
    }

    func testPlainTextKeepsADashOnlyBodyRow() {
        // Only the row right after the header is the alignment row. A later body
        // row whose cells are all dashes/colons (`| - |`) is data, not a
        // separator — dropping it lost content.
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "| Status |\n|--------|\n| - |\n| : |"),
            "Status\n-\n:"
        )
    }

    func testPlainTextPreservesCRLFDominantLineEndings() {
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "# Title\r\n- **Item**\r\nplain"),
            "Title\r\nItem\r\nplain"
        )
    }

    func testPlainTextPreservesClassicMacLineEndingsWithoutStrayCarriageReturns() {
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "# Title\r- **Item**\rplain"),
            "Title\rItem\rplain"
        )
    }

    func testPlainTextUsesMostCommonLineEndingForMixedSelections() {
        XCTAssertEqual(
            MarkdownClipboardCommands.plainText(from: "# Title\r\n- **Item**\n> quote\r\nplain"),
            "Title\r\nItem\r\nquote\r\nplain"
        )
    }

    @MainActor
    func testCopyAsHTMLWritesRenderedSelectionToPasteboard() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Intro\n\n## Title\n\nA **strong** word"
        container.updateText(source)
        let selectedRange = (source as NSString).range(of: "## Title\n\nA **strong** word")
        container.textView.setSelectedRange(selectedRange)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        NotificationCenter.default.post(name: .copyHiMarkdownAsHTML, object: nil)

        let html = try? XCTUnwrap(pasteboard.string(forType: .html))
        XCTAssertTrue(html?.contains("<h2 id=\"title\">Title</h2>") ?? false, html ?? "")
        XCTAssertTrue(html?.contains("<strong>strong</strong>") ?? false, html ?? "")
        XCTAssertEqual(pasteboard.string(forType: .string), "Title\n\nA strong word")
    }

    @MainActor
    func testPasteAsPlainTextReplacesAllSelectedRanges() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Replace **one** and *two*."
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: (source as NSString).range(of: "**one**")),
            NSValue(range: (source as NSString).range(of: "*two*"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("plain", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Replace plain and plain.")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 23, length: 0))
    }

    @MainActor
    func testPasteAsPlainTextDistributesMatchingLinesAcrossSelectedRanges() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Replace **one** and *two*."
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: (source as NSString).range(of: "**one**")),
            NSValue(range: (source as NSString).range(of: "*two*"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("first\nsecond", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Replace first and second.")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 24, length: 0))
    }

    @MainActor
    func testPasteAsPlainTextNormalizesLineEndingsToCRLFDocument() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.preferredLineEnding = .crlf
        container.updateText("Before\r\nAfter")
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("one\ntwo\rthree\r\n", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Before\r\none\r\ntwo\r\nthree\r\nAfter")
    }

    @MainActor
    func testPasteAsPlainTextNormalizesCRLFToLFInLineEndinglessDocument() {
        let editor = makeFocusedEditor()
        let container = editor.container

        // A document with no detectable line ending (empty / single line) has no
        // convention yet; a CRLF paste must normalize to LF rather than seeding
        // raw carriage returns into the source.
        container.updateText("Before")
        container.textView.setSelectedRange(NSRange(location: 6, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("one\r\ntwo\rthree", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Beforeone\ntwo\nthree")
    }

    @MainActor
    func testPasteAsPlainTextKeepsPasteboardLineEndingsForMixedDocuments() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.preferredLineEnding = .mixed
        container.updateText("Before\r\nAfter\n")
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("one\ntwo", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Before\r\none\ntwoAfter\n")
    }

    @MainActor
    func testNativePlainTextPasteNormalizesLineEndingsToCRLFDocument() {
        let container = MarkdownTextViewContainer()

        container.preferredLineEnding = .crlf
        container.updateText("Before\r\nAfter")
        container.textView.setSelectedRange(NSRange(location: 8, length: 0))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("one\ntwo", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Before\r\none\r\ntwoAfter")
    }

    @MainActor
    func testDistributedPlainTextPasteRestoresWithSingleUndo() {
        let editor = makeFocusedEditor()
        let container = editor.container

        let source = "Replace **one** and *two*."
        container.updateText(source)
        let originalSelection = [
            NSValue(range: (source as NSString).range(of: "**one**")),
            NSValue(range: (source as NSString).range(of: "*two*"))
        ]
        container.textView.selectedRanges = originalSelection

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("first\nsecond", forType: .string)
        NotificationCenter.default.post(name: .pasteHiMarkdownAsPlainText, object: nil)

        XCTAssertEqual(container.textView.string, "Replace first and second.")
        let pastedSelection = container.textView.selectedRanges

        for _ in 0..<3 {
            container.textView.undoManager?.undo()
            container.applyMarkdownRendering(preservingSelection: true)

            XCTAssertEqual(container.textView.string, source)
            XCTAssertEqual(container.textView.selectedRanges, originalSelection)

            container.textView.undoManager?.redo()
            container.applyMarkdownRendering(preservingSelection: true)

            XCTAssertEqual(container.textView.string, "Replace first and second.")
            XCTAssertEqual(container.textView.selectedRanges, pastedSelection)
        }
    }

    @MainActor
    func testCopyFilePathWritesSavedDocumentPath() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let url = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        container.documentURL = url

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        NotificationCenter.default.post(name: .copyHiMarkdownFilePath, object: nil)

        XCTAssertEqual(pasteboard.string(forType: .string), url.path)
    }

    @MainActor
    func testCopyFilePathNoOpsForUnsavedDocument() {
        let editor = makeFocusedEditor()
        let container = editor.container
        container.documentURL = nil

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("existing", forType: .string)
        NotificationCenter.default.post(name: .copyHiMarkdownFilePath, object: nil)

        XCTAssertEqual(pasteboard.string(forType: .string), "existing")
    }

    @MainActor
    func testRevealInFinderNotificationUsesFocusedSavedDocumentURL() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let url = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        var revealedURLs: [URL] = []
        container.documentURL = url
        container.revealDocumentInFinder = { revealedURLs = $0 }

        NotificationCenter.default.post(name: .revealHiMarkdownFileInFinder, object: nil)

        XCTAssertEqual(revealedURLs, [url])
    }

    @MainActor
    func testRevealInFinderNotificationNoOpsForUnsavedDocument() {
        let editor = makeFocusedEditor()
        let container = editor.container
        var didReveal = false
        container.documentURL = nil
        container.revealDocumentInFinder = { _ in didReveal = true }

        NotificationCenter.default.post(name: .revealHiMarkdownFileInFinder, object: nil)

        XCTAssertFalse(didReveal)
    }

    @MainActor
    func testShareNotificationUsesFocusedSavedDocumentURL() {
        let editor = makeFocusedEditor()
        let container = editor.container
        let url = URL(fileURLWithPath: "/Users/example/Notes/post.md")
        var sharedURL: URL?
        container.documentURL = url
        container.shareDocument = { url, _ in sharedURL = url }

        NotificationCenter.default.post(name: .shareHiMarkdownDocument, object: nil)

        XCTAssertEqual(sharedURL, url)
    }

    @MainActor
    func testShareNotificationNoOpsForUnsavedDocument() {
        let editor = makeFocusedEditor()
        let container = editor.container
        var didShare = false
        container.documentURL = nil
        container.shareDocument = { _, _ in didShare = true }

        NotificationCenter.default.post(name: .shareHiMarkdownDocument, object: nil)

        XCTAssertFalse(didShare)
    }

    @MainActor
    private func makeFocusedEditor() -> FocusedEditor {
        let container = MarkdownTextViewContainer()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        window.makeFirstResponder(container.textView)
        return FocusedEditor(container: container, window: window)
    }
}

private struct FocusedEditor {
    let container: MarkdownTextViewContainer
    let window: NSWindow
}
