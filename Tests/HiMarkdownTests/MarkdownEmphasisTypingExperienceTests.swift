import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownEmphasisTypingExperienceTests: XCTestCase {
    func testTheFirstLetterAfterAClosingMarkerDoesNotMoveOnTheNextRender() throws {
        for text in ["## `command`", "Try `it`", "**Plan**", "> *Note*", "[Map](./trip.md)", "~~done~~"] {
            let (host, coordinator) = makeEditor(text)
            defer { withExtendedLifetime(coordinator) {} }
            let container = host.container
            let view = container.textView
            let storage = try XCTUnwrap(view.textStorage)
            let start = text.utf16.count
            func caret() -> NSRect {
                view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            }
            view.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, text + "Z")
            let first = caret()
            let style = storage.attributes(at: start, effectiveRange: nil)
            container.applyMarkdownRendering(preservingSelection: true)
            let settled = caret()
            let final = storage.attributes(at: start, effectiveRange: nil)
            XCTAssertEqual(first.minX, settled.minX, accuracy: 1, text)
            XCTAssertEqual(first.maxY, settled.maxY, accuracy: 1, text)
            XCTAssertEqual(first.height, settled.height, accuracy: 1, text)
            XCTAssertEqual(style[.font] as? NSFont, final[.font] as? NSFont, text)
            XCTAssertEqual(style[.foregroundColor] as? NSColor, final[.foregroundColor] as? NSColor, text)
            view.undoManager?.undo()
            XCTAssertEqual(view.string, text)
            XCTAssertEqual(view.selectedRange().location, start)
        }
    }

    func testThematicBreakTypingKeepsTheSourceAndNextParagraphClean() throws {
        for marks in ["***", "* * *", "___"] {
            let (editor, coordinator) = makeEditor()
            defer { withExtendedLifetime(coordinator) {} }
            for (index, marker) in marks.enumerated() {
                type(String(marker), in: editor)
                XCTAssertEqual(editor.container.textView.string, String(marks.prefix(index + 1)))
            }
            let view = editor.container.textView
            view.insertNewline(nil)
            type("After", in: editor)
            XCTAssertEqual(view.string, marks + "\nAfter")
            XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
            let blocks = editor.container.currentParsedDocument(source: view.string).blocks
            XCTAssertEqual(blocks.map(\.kind), [.thematicBreak, .paragraph])
        }
    }

    func testLeadingEmphasisAndListMarkersStayLiteralThroughTyping() throws {
        for line in [
            "***both***",
            "___both___",
            "**strong**",
            "*emphasis*",
            "> ***both***",
            "- ***both***",
            "* groceries"
        ] {
            let (editor, coordinator) = makeEditor()
            defer { withExtendedLifetime(coordinator) {} }
            for character in line {
                type(String(character), in: editor)
            }
            let view = editor.container.textView
            XCTAssertEqual(view.string, line)
            XCTAssertEqual(view.selectedRange().location, line.utf16.count)
            if line.contains("both") {
                XCTAssertEqual(
                    editor.container.currentParsedDocument(source: view.string).spans.first?.kind,
                    .strongEmphasis
                )
            }
        }
    }

    func testConsecutiveInlineMarkersGrowTheSamePair() {
        for delimiter in ["*", "_"] {
            let prefix = "Use "
            let (editor, coordinator) = makeEditor(prefix)
            defer { withExtendedLifetime(coordinator) {} }
            let view = editor.container.textView
            for count in 1...3 {
                type(delimiter, in: editor)
                XCTAssertEqual(view.string, prefix + String(repeating: delimiter, count: count * 2))
                XCTAssertEqual(view.selectedRange().location, prefix.utf16.count + count)
            }
            type("bold", in: editor)
            type(delimiter + delimiter + delimiter, in: editor, oneKeyAtATime: true)
            XCTAssertEqual(
                view.string,
                prefix + String(repeating: delimiter, count: 3) + "bold" + String(repeating: delimiter, count: 3)
            )
            XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
        }
    }

    func testMovingAwayFromAnInlinePairPreservesAuthoredMarkers() {
        let (editor, coordinator) = makeEditor("Start ")
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        type("*", in: editor)
        let insidePair = view.selectedRange()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.setSelectedRange(insidePair)
        type(" ", in: editor)
        XCTAssertEqual(view.string, "Start * *")
    }

    func testSpaceRemovesOnlyTheSyntheticClosingRun() {
        let (editor, coordinator) = makeEditor("Start ")
        defer { withExtendedLifetime(coordinator) {} }
        type("***", in: editor, oneKeyAtATime: true)
        type(" ", in: editor)
        XCTAssertEqual(editor.container.textView.string, "Start *** ")
    }

    func testTypingADelimiterStillWrapsSelection() {
        for prefix in ["", "> ", "> * ", "- [ ] ", "## "] {
            let source = prefix + "word"
            let (editor, coordinator) = makeEditor(source)
            defer { withExtendedLifetime(coordinator) {} }
            let view = editor.container.textView
            view.setSelectedRange(NSRange(location: 0, length: source.utf16.count))
            type("*", in: editor)
            XCTAssertEqual(view.string, prefix + "*word*")
            XCTAssertEqual(view.selectedRange(), NSRange(location: prefix.utf16.count + 1, length: 4))
        }
    }

    func testInlinePairStillOpensInsideAStarBullet() {
        for bullet in ["* ", "> * "] {
            let text = bullet + "Groceries "
            let (editor, coordinator) = makeEditor(text)
            defer { withExtendedLifetime(coordinator) {} }
            type("*", in: editor)
            XCTAssertEqual(editor.container.textView.string, text + "**")
        }
    }

    func testReturnDropsTheSyntheticClosingRun() {
        let (editor, coordinator) = makeEditor("Use ")
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        type("***", in: editor, oneKeyAtATime: true)
        view.insertNewline(nil)
        XCTAssertEqual(view.string, "Use ***\n\n")
        XCTAssertEqual(view.selectedRange().location, view.string.utf16.count)
    }

    func testBackspaceShrinksAnEmptyPairAndSpaceDropsWhatRemains() {
        let (editor, coordinator) = makeEditor("Use ")
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        type("***", in: editor, oneKeyAtATime: true)
        view.deleteBackward(nil)
        XCTAssertEqual(view.string, "Use ****")
        XCTAssertEqual(view.selectedRange().location, "Use **".utf16.count)
        type(" ", in: editor)
        XCTAssertEqual(view.string, "Use ** ")
    }

    func testWhitespaceRemovesAllSyntheticClosersInMixedEmptyPairs() {
        let (editor, coordinator) = makeEditor("Use ")
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        type("*_", in: editor, oneKeyAtATime: true)
        XCTAssertEqual(view.string, "Use *__*")
        view.insertTab(nil)
        XCTAssertEqual(view.string, "Use *_\t")
    }

    func testTypingProseOnARuleRevealsTheTextImmediately() throws {
        let (editor, coordinator) = makeEditor("***")
        defer { withExtendedLifetime(coordinator) {} }
        let view = editor.container.textView
        let storage = try XCTUnwrap(view.textStorage)
        XCTAssertNotNil(storage.attribute(.hiMarkdownThematicBreakLine, at: 0, effectiveRange: nil))
        view.insertText("b", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, "***b")
        XCTAssertNil(storage.attribute(.hiMarkdownThematicBreakLine, at: 0, effectiveRange: nil))
        XCTAssertNotEqual(storage.attribute(.foregroundColor, at: 3, effectiveRange: nil) as? NSColor, .clear)
    }

    private func makeEditor(_ text: String = "") -> (MarkdownTextViewFocusedEditor, MarkdownEditorCoordinator) {
        let editor = makeMarkdownTextViewFocusedEditor()
        editor.window.layoutIfNeeded()
        let coordinator = MarkdownEditorCoordinator(text: .constant(text))
        editor.container.textView.delegate = coordinator
        editor.container.updateText(text)
        editor.container.textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        return (editor, coordinator)
    }

    private func type(_ string: String, in editor: MarkdownTextViewFocusedEditor, oneKeyAtATime: Bool = false) {
        let keys = oneKeyAtATime ? string.map(String.init) : [string]
        for key in keys {
            let view = editor.container.textView
            view.insertText(key, replacementRange: view.selectedRange())
            editor.container.applyMarkdownRendering(preservingSelection: true)
        }
    }
}
