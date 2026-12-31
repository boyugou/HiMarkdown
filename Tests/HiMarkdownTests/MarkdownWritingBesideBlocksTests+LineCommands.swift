import AppKit
import XCTest
@testable import HiMarkdown

extension MarkdownWritingBesideBlocksTests {
    func testEmptyWritingPositionHasNoHiddenSourceLineToCutOrMove() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Keep my clipboard", forType: .string)
        let table = "| Name | Item |\n| --- | --- |\n| A | B |"
        for block in ["[toc]", "---", table, "~~~swift\nlet count = 1\n~~~", "> ~~~\n> x\n> ~~~"] {
            for above in [true, false] {
                if above, block.contains("~~~") { continue }
                let source = above ? block + "\n\n# Plan" : "# Plan\n\n" + block
                withEditor(source) { container, editor in
                    let view = container.textView
                    if above { view.moveToBeginningOfDocument(nil) } else { view.moveToEndOfDocument(nil) }
                    let insertion = view.selectedRange()
                    XCTAssertNotNil(container.writingParagraph(in: insertion), source)
                    view.copyMarkdown(to: board)
                    view.cutMarkdown(to: board)
                    container.deleteCurrentLine()
                    container.duplicateCurrentLine()
                    container.moveCurrentLineUp()
                    container.moveCurrentLineDown()
                    container.selectCurrentLine()
                    container.selectCurrentParagraph()
                    container.selectCurrentWord()
                    XCTAssertEqual(view.string, source)
                    XCTAssertEqual(editor.currentText, source)
                    XCTAssertEqual(view.selectedRange(), insertion)
                    XCTAssertEqual(board.string(forType: .string), "Keep my clipboard")
                    XCTAssertFalse(view.undoManager?.canUndo == true)
                }
            }
        }
    }

    func testCutAndCopyImmediatelyAfterReturnTargetOnlyTheNewLine() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let key = EditorPreferences.copyPlainTextByDefaultKey
        let original = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(original, forKey: key) }
        for sourceMode in [false, true] {
            for plain in [false, true] {
                UserDefaults.standard.set(plain, forKey: key)
                for ending in ["\n", "\r\n", "\r"] {
                    let body = "One" + ending + "**Two**"
                    let source = body + ending
                    withEditor(source) { container, editor in
                        container.sourceCodeMode = sourceMode
                        let view = container.textView
                        view.moveToEndOfDocument(nil)
                        let insertion = view.selectedRange()
                        board.clearContents()
                        view.copyMarkdown(to: board)
                        XCTAssertEqual(board.string(forType: .string), ending)
                        board.clearContents()
                        view.cutMarkdown(to: board)
                        XCTAssertEqual(board.string(forType: .string), ending)
                        XCTAssertEqual(view.string, body)
                        XCTAssertEqual(editor.currentText, body)
                        view.undoManager?.undo()
                        XCTAssertEqual(view.string, source)
                        XCTAssertEqual(view.selectedRange(), insertion)
                        view.undoManager?.redo()
                        XCTAssertEqual(view.string, body)
                    }
                }
            }
        }
    }

    func testCutOrDeleteTheLastRealLineAndKeepTypingOutsideTheFence() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for cut in [true, false] {
            let block = "~~~swift\r\nlet count = 1\r\n~~~"
            let source = block + "\r\n"
            withEditor(source) { container, editor in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                if cut { view.cutMarkdown(to: board) } else { container.deleteCurrentLine() }
                XCTAssertEqual(view.string, block)
                view.undoManager?.undo()
                XCTAssertEqual(view.string, source)
                view.undoManager?.redo()
                XCTAssertEqual(view.string, block)
                view.insertText("Notes", replacementRange: here)
                XCTAssertEqual(view.string, source + "Notes")
                XCTAssertEqual(editor.currentText, view.string)
            }
        }
    }

    func testMovingBlankLineAcrossAGridOrFenceKeepsTheBlockWhole() throws {
        for block in ["| Name | Item |\n| --- | --- |\n| A | B |", "~~~swift\nlet x = 1\n~~~", "> ~~~\n> x\n> ~~~"] {
            let source = block + "\n"
            try withEditor(source) { container, editor in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                let undo = try XCTUnwrap(view.undoManager)
                // Two key presses happen in distinct AppKit events.
                undo.groupsByEvent = false
                undo.beginUndoGrouping()
                container.moveCurrentLineUp()
                undo.endUndoGrouping()
                XCTAssertEqual(view.string, "\n" + block)
                XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
                XCTAssertEqual(editor.currentText, view.string)
                undo.beginUndoGrouping()
                container.moveCurrentLineDown()
                undo.endUndoGrouping()
                XCTAssertEqual(view.string, source)
                XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
                undo.undo()
                XCTAssertEqual(view.string, "\n" + block)
                undo.undo()
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testMovingWithinCodeStopsBeforeTheHiddenClosingLine() {
        let source = "~~~\nA\nB\n~~~"
        withEditor(source) { container, _ in
            let view = container.textView
            view.setSelectedRange(NSRange(location: 4, length: 0))
            container.moveCurrentLineDown()
            XCTAssertEqual(view.string, "~~~\nB\nA\n~~~")
            container.moveCurrentLineDown()
            XCTAssertEqual(view.string, "~~~\nB\nA\n~~~")
            XCTAssertEqual(view.selectedRange(), NSRange(location: 6, length: 0))
        }
    }

    func testSourceModeStillCutsAnExplicitClosingDelimiter() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let source = "~~~\ntext\n~~~"
        withEditor(source) { container, _ in
            container.sourceCodeMode = true
            let view = container.textView
            view.moveToEndOfDocument(nil)
            view.cutMarkdown(to: board)
            XCTAssertEqual(view.string, "~~~\ntext")
            XCTAssertEqual(board.string(forType: .string), "~~~\n")
            view.undoManager?.undo()
            XCTAssertEqual(view.string, source)
        }
    }
}
