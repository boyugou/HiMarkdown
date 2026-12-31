import AppKit
import XCTest
@testable import HiMarkdown

extension MarkdownWritingBesideBlocksTests {
    func testExtendingFromTheWritingLineSelectsOneWholePanelAndReversesToProse() {
        for panel in ["~~~\nabc\n~~~", "> ~~~\n> abc\n> ~~~", "~~~swift\r\n注释\r\n~~~"] {
            let source = "Note\n" + panel
            withEditor(source) { container, _ in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                view.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:)))
                XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: panel))
                view.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:)))
                XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
                view.insertText("X", replacementRange: here)
                XCTAssertEqual(view.string, source + (source.contains("\r\n") ? "\r\nX" : "\nX"))
            }
        }
    }

    func testShiftUpThroughTheLastProseLineDoesNotReplaceAClosingFence() {
        for panel in ["~~~\nabc\n~~~", "1. ~~~\n   abc\n   ~~~", "> ~~~\n> abc\n> ~~~"] {
            let source = panel + "\nN"
            withEditor(source) { container, _ in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                view.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:)))
                XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: "N"))
                view.insertText("X", replacementRange: here)
                XCTAssertEqual(view.string, panel + "\nX")
                view.undoManager?.undo()
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testSelectingTowardAPanelNeverPicksJustTheLineBreak() {
        for newline in ["\n", "\r\n"] {
            let block = ["~~~", "abc", "~~~"].joined(separator: newline)
            let source = "L" + newline + block + newline + "R"
            let start = (source as NSString).range(of: "R").location
            for forward in [false, true] {
                withEditor(source) { container, _ in
                    let view = container.textView
                    let caret = NSRange(location: forward ? 1 : start, length: 0)
                    view.setSelectedRange(caret)
                    let left = #selector(NSResponder.moveLeftAndModifySelection(_:))
                    let right = #selector(NSResponder.moveRightAndModifySelection(_:))
                    view.doCommand(by: forward ? right : left)
                    let expected = forward ? newline + block : block + newline
                    XCTAssertEqual(view.selectedRange(), (source as NSString).range(of: expected))
                    view.doCommand(by: forward ? left : right)
                    XCTAssertEqual(view.selectedRange(), caret)
                    view.insertText("X", replacementRange: here)
                    XCTAssertEqual(view.string, (source as NSString).replacingCharacters(in: caret, with: "X"))
                }
            }
        }
    }

    func testExtendingFromInsideCodeKeepsTheDelimitersIntact() {
        for panel in [
            "~~~\nabc\n~~~", "~~~\nabc\n~~~\nN", "> ~~~\n> abc\n> ~~~\nN", "1. ~~~\n   abc\n   ~~~\nN",
            "L\n~~~\nabc\n~~~\nMore prose", "L\r\n~~~\r\nabc\r\n~~~\r\nR"
        ] {
            let text = panel as NSString
            for forward in [false, true] {
                withEditor(panel) { container, _ in
                    let view = container.textView
                    let index = text.range(of: "abc").location + (forward ? 2 : 0)
                    view.setSelectedRange(NSRange(location: index, length: 0))
                    view.doCommand(
                        by: forward
                            ? #selector(NSResponder.moveDownAndModifySelection(_:))
                            : #selector(NSResponder.moveLeftAndModifySelection(_:))
                    )
                    let expected = NSRange(location: index, length: forward ? 1 : 0)
                    XCTAssertEqual(view.selectedRange(), expected, panel)
                    view.insertText("X", replacementRange: here)
                    XCTAssertEqual(view.string, text.replacingCharacters(in: expected, with: "X"))
                }
            }
        }
    }

    func testStartingAtTheEndOfQuotedCodeCannotSelectItsHiddenLineBreak() {
        let source = "> ~~~\n> abc\n> ~~~\nN"
        withEditor(source) { container, _ in
            let view = container.textView
            let end = NSMaxRange((source as NSString).range(of: "abc"))
            let caret = NSRange(location: end, length: 0)
            view.setSelectedRange(caret)
            view.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
            XCTAssertEqual(view.selectedRange(), caret)
            view.insertText("d", replacementRange: here)
            XCTAssertEqual(view.string, "> ~~~\n> abcd\n> ~~~\nN")
        }
    }

    func testSourceSelectionCanStillEditAnIndividualFenceCharacter() {
        let source = "~~~\nabc\n~~~"
        withEditor(source) { container, _ in
            container.sourceCodeMode = true
            let view = container.textView
            view.moveToEndOfDocument(nil)
            view.doCommand(by: #selector(NSResponder.moveLeftAndModifySelection(_:)))
            XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count - 1, length: 1))
        }
    }

    func testClickOnTheWritingLineStaysBelowTheDrawing() throws {
        for source in [
            "~~~swift\nabc\n~~~",
            "1. ~~~\n   abc\n   ~~~",
            "> ~~~\n> abc\n> ~~~",
            "Note\n\n---",
            "# One\n\n[toc]"
        ] {
            try withEditor(source) { container, _ in
                let view = container.textView
                let window = try XCTUnwrap(view.window)
                let last = NSRange(location: source.utf16.count, length: 0)
                view.moveToEndOfDocument(nil)
                let caret = view.convert(window.convertFromScreen(
                    view.firstRect(forCharacterRange: last, actualRange: nil)
                ), from: nil)
                let point = NSPoint(x: caret.minX + 3, y: caret.midY)
                let index = view.characterIndexForInsertion(at: point)
                let bottom = try XCTUnwrap(
                    view.codeBlockPanels().last?.rect.maxY
                        ?? view.generatedBlockRect(at: last.location - 1)?.maxY
                )
                XCTAssertGreaterThan(point.y, bottom)
                XCTAssertFalse(view.placeCaretBelowLastBlock(
                    at: NSPoint(x: point.x, y: bottom - 2), characterLocation: index
                ))
                let code = (source as NSString).range(of: "abc")
                view.setSelectedRange(NSRange(location: code.location == NSNotFound ? 0 : code.location, length: 0))
                container.applyMarkdownRendering(preservingSelection: true)
                guard view.placeCaretBelowLastBlock(
                    at: point, characterLocation: view.characterIndexForInsertion(at: point)
                ) else { return XCTFail(source) }
                let click = try XCTUnwrap(NSEvent.mouseEvent(
                    with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
                    timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                    clickCount: 1, pressure: 1
                ))
                view.mouseDown(with: click)
                XCTAssertEqual(view.string, source)
                XCTAssertEqual(view.selectedRange(), last)
                view.insertText("N", replacementRange: here)
                XCTAssertEqual(view.string, source + "\nN")
            }
        }
    }

    func testBackspaceAtTheLastBlankLineKeepsFurtherTypingOutsideTheBlock() throws {
        for newline in ["\n", "\r\n"] {
            for rows in [["~~~", "abc", "~~~"], ["> ~~~", "> abc", "> ~~~"], ["# Heading", "", "[toc]"]] {
                let block = rows.joined(separator: newline)
                let source = block + newline
                for replay in [false, true] {
                    try withEditor(source) { container, _ in
                        let view = container.textView
                        view.moveToEndOfDocument(nil)
                        view.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                        XCTAssertEqual(view.string, block)
                        if replay {
                            let undo = try XCTUnwrap(view.undoManager)
                            undo.undo()
                            XCTAssertEqual(view.string, source)
                            undo.redo()
                            XCTAssertEqual(view.string, block)
                        }
                        view.insertText("Q", replacementRange: here)
                        XCTAssertEqual(view.string, source + "Q")
                    }
                }
            }
        }
    }

    func testDeletingTheLeadingBlankLineMovesIntoCodeInsteadOfItsOpeningFence() {
        for newline in ["\n", "\r\n"] {
            let block = ["~~~", "example", "~~~"].joined(separator: newline)
            withEditor(newline + block) { container, _ in
                let view = container.textView
                view.setSelectedRange(NSRange(location: 0, length: 0))
                view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
                XCTAssertEqual(view.string, block)
                view.insertText("Q", replacementRange: here)
                XCTAssertEqual(view.string, ["~~~", "Qexample", "~~~"].joined(separator: newline))
            }
        }
    }

    func testDeletingTheFirstEmptyLineKeepsDisplayMathPaired() {
        withEditor("\n$$\nx\n$$") { container, _ in
            let view = container.textView
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.doCommand(by: #selector(NSResponder.deleteForward(_:)))
            view.insertText("2", replacementRange: here)
            XCTAssertEqual(view.string, "$$\n2x\n$$")
        }
    }

    func testDroppingAnImageAwayFromTheCaretDoesNotSplitInvisibleSource() throws {
        let image = "![Empty](/tmp/Empty.png)"
        let url = URL(fileURLWithPath: "/tmp/Empty.png")
        for (block, marker, newline) in [
            ("~~~\nabc\n~~~", "~~~", "\n"),
            ("> ~~~\n> abc\n> ~~~", "~~~", "\n"),
            ("~~~\r\nabc\r\n~~~", "~~~", "\r\n"),
            ("# Heading\n\n[toc]", "[toc]", "\n"),
            ("---", "---", "\n"),
            ("| A | B |\n| --- | --- |\n| 1 | 2 |", " 1 ", "\n\n")
        ] {
            for tail in ["", newline + "# Notes"] {
                let source = block + tail
                try withEditor(source) { container, _ in
                    let view = container.textView
                    view.moveToBeginningOfDocument(nil)
                    let raw = (block as NSString).range(of: marker, options: .backwards).location + 1
                    let hit = view.frozenBlockMarkupCaretRedirect(forCharacterIndex: raw) ?? raw
                    let target = view.dropIndexRedirectedPastConcealedBlock(hit)
                    XCTAssertTrue(container.insertImageReference(for: url, at: target))
                    let expected = block + newline + image + tail
                    XCTAssertEqual(view.string, expected)
                    let undo = try XCTUnwrap(view.undoManager)
                    undo.undo()
                    XCTAssertEqual(view.string, source)
                    undo.redo()
                    XCTAssertEqual(view.string, expected)
                }
            }
        }
    }

    func testInsertingAnImageAtTheWritingLineUndoesInOneStep() throws {
        let url = URL(fileURLWithPath: "/tmp/Empty.png")
        for source in ["~~~swift\nabc\n~~~", "---", "# Plan\n\n[toc]"] {
            try withEditor(source) { container, _ in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                XCTAssertTrue(container.insertImageReferenceReplacingSelection(for: url))
                let expected = source + "\n![Empty](/tmp/Empty.png)"
                XCTAssertEqual(view.string, expected)
                let undo = try XCTUnwrap(view.undoManager)
                undo.undo()
                XCTAssertEqual(view.string, source)
                undo.redo()
                XCTAssertEqual(view.string, expected)
                undo.undo()
                view.insertText("N", replacementRange: here)
                XCTAssertEqual(view.string, source + "\nN")
            }
        }
    }
}
