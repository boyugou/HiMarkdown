import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownWritingBesideBlocksTests: XCTestCase {
    private let grid = "|1|2|\n|---|---|\n|3|4|\n|5|6|"
    private let here = NSRange(location: NSNotFound, length: 0)

    private func withEditor(
        _ text: String, _ check: (MarkdownTextViewContainer, MarkdownEditorCoordinator) throws -> Void
    ) rethrows {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        var source = text
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        container.textView.delegate = coordinator
        container.textView.layoutManager?.delegate = container.spellCheckLayoutDelegate
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        defer { withExtendedLifetime(editor) {} }
        try check(container, coordinator)
    }

    func testTypingAfterTheLastGridWritesProseAndUndoLeavesTheOriginalFile() throws {
        for newline in ["\n", "\r\n", "\r"] {
            let source = "Notes" + newline + newline + grid.replacingOccurrences(of: "\n", with: newline)
            try withEditor(source) { container, coordinator in
                let view = container.textView
                let undo = try XCTUnwrap(view.undoManager)
                view.moveToEndOfDocument(nil)
                XCTAssertEqual(view.string, source)
                XCTAssertEqual(view.selectedRange(), NSRange(location: source.utf16.count, length: 0))
                let range = try XCTUnwrap(view.frozenTableBlock(containing: source.utf16.count))
                let table = try XCTUnwrap(view.renderedGrid(in: range))
                let screen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                let caret = view.convert(try XCTUnwrap(view.window).convertFromScreen(screen), from: nil)
                XCTAssertGreaterThanOrEqual(caret.minY, table.rect.maxY - 1)
                XCTAssertGreaterThan(caret.height, 8)
                XCTAssertLessThan(caret.height, 48)
                view.insertText("7", replacementRange: here)
                container.applyMarkdownRendering(preservingSelection: true)
                let expected = source + newline + newline + "7"
                XCTAssertEqual(view.string, expected)
                XCTAssertEqual(coordinator.currentText, expected)
                XCTAssertEqual(view.selectedRange().location, expected.utf16.count)
                XCTAssertEqual(view.frozenTableBlock(containing: range.location), range)
                undo.undo()
                XCTAssertEqual(view.string, source)
                undo.redo()
                XCTAssertEqual(view.string, expected)
            }
        }
    }

    func testJumpingToTheGridBeforeThePreviousKeystrokeRenders() {
        withEditor("Note\n\n" + grid) { container, coordinator in
            let view = container.textView
            view.setSelectedRange(NSRange(location: 4, length: 0))
            view.insertText("s", replacementRange: here)
            view.moveToEndOfDocument(nil)
            view.insertText("7", replacementRange: here)
            XCTAssertEqual(view.string, "Notes\n\n" + grid + "\n\n7")
            XCTAssertEqual(coordinator.currentText, view.string)
        }
    }

    func testTypingAtTheStartLeavesTheHeaderAndItsFirstCellUntouched() {
        withEditor(grid) { container, _ in
            let view = container.textView
            view.moveToBeginningOfDocument(nil)
            view.insertText("H", replacementRange: here)
            view.insertText("i", replacementRange: here)
            XCTAssertEqual(view.string, "Hi\n\n" + grid)
            XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 0))
        }
    }

    func testPunctuationDoesNotReadOrReplaceTheLastCell() {
        overridePreference(EditorPreferences.smartPunctuationKey, with: true)
        overridePreference(EditorPreferences.autoPairDelimitersKey, with: true)
        let source = "A|B\n---|---\nx|y-"
        for (key, expected) in [("-", "-"), ("\"", "“"), ("(", "()")] {
            withEditor(source) { container, _ in
                let view = container.textView
                view.moveToEndOfDocument(nil)
                view.insertText(key, replacementRange: here)
                XCTAssertEqual(view.string, source + "\n\n" + expected)
                XCTAssertEqual(view.selectedRange().location, source.utf16.count + 3)
                view.undoManager?.undo()
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testTheFirstCandidateCanBeChangedCancelledOrCommittedAtEitherEdge() {
        for before in [false, true] {
            withEditor(grid) { container, coordinator in
                let view = container.textView
                if before { view.moveToBeginningOfDocument(nil) } else { view.moveToEndOfDocument(nil) }
                let initial = view.selectedRange()
                @MainActor func caret() -> NSRect {
                    container.forceVisibleTextLayout()
                    return view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                }
                let line = caret().maxY
                @MainActor func compose(_ value: String) {
                    view.setMarkedText(
                        value, selectedRange: NSRange(location: value.utf16.count, length: 0), replacementRange: here
                    )
                    XCTAssertEqual(caret().maxY, line, accuracy: 1)
                }
                compose("n")
                compose("ni")
                XCTAssertTrue(view.hasMarkedText())
                XCTAssertEqual(coordinator.currentText, grid)
                XCTAssertGreaterThan(
                    view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil).height,
                    8
                )
                compose("")
                XCTAssertEqual(view.string, grid)
                XCTAssertEqual(view.selectedRange(), initial)
                compose("ni")
                view.insertText("你", replacementRange: here)
                let expected = before ? "你\n\n" + grid : grid + "\n\n你"
                XCTAssertEqual(view.string, expected)
                XCTAssertEqual(coordinator.currentText, expected)
                XCTAssertEqual(caret().maxY, line, accuracy: 1)
                view.undoManager?.undo()
                XCTAssertEqual(view.string, grid)
            }
        }
    }

    func testPartialConversionUndoesTheEntireCandidateAndRestoresTheWritingPosition() throws {
        for before in [false, true] {
            for usingMarkedText in [true, false] {
                try withEditor(grid) { container, coordinator in
                    let view = container.textView
                    let undo = try XCTUnwrap(view.undoManager)
                    if before { view.moveToBeginningOfDocument(nil) } else { view.moveToEndOfDocument(nil) }
                    let initial = view.selectedRange()
                    view.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: here)
                    let syllable = NSRange(location: view.markedRange().location, length: 2)
                    if usingMarkedText {
                        view.setMarkedText(
                            "你", selectedRange: NSRange(location: 1, length: 0), replacementRange: syllable
                        )
                        XCTAssertEqual(coordinator.currentText, grid)
                        view.unmarkText()
                    } else {
                        view.insertText("你", replacementRange: syllable)
                    }
                    let expected = before ? "你hao\n\n" + grid : grid + "\n\n你hao"
                    XCTAssertEqual(view.string, expected)
                    XCTAssertEqual(coordinator.currentText, expected)
                    XCTAssertFalse(view.hasMarkedText())
                    undo.undo()
                    XCTAssertEqual(view.string, grid)
                    XCTAssertEqual(view.selectedRange(), initial)
                    XCTAssertEqual(coordinator.currentText, grid)
                    undo.redo()
                    XCTAssertEqual(view.string, expected)
                }
            }
        }
    }

    func testSourceModeAndAnExistingWritingLineKeepLiteralInput() {
        for sourceMode in [false, true] {
            let source = sourceMode ? grid : grid + "\n"
            withEditor(source) { container, _ in
                container.sourceCodeMode = sourceMode
                let view = container.textView
                view.moveToEndOfDocument(nil)
                view.insertText("7", replacementRange: here)
                XCTAssertEqual(view.string, source + "7")
            }
        }
    }
}
