import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownTypingHelpTests: XCTestCase {
    private func help(_ source: String, caretBefore text: String? = nil) -> MarkdownTypingHelp {
        let controller = EditingControlSupport.editor(source, caretBefore: text)
        controller.typingHelp.update()
        return controller.textView.typingHelp
    }

    func testProseGetsHelpAndCodeDoesNot() {
        let prose = MarkdownTypingHelp.prose(correctsSpelling: true)
        XCTAssertEqual(help("Some words"), prose)
        XCTAssertEqual(help("- [ ] Buy bread", caretBefore: "bread"), prose)
        for marker in ["- ", "- [ ] ", "2. ", "## ", "> "] {
            XCTAssertEqual(
                help("Intro\n\n" + marker), .prose(correctsSpelling: true, startsText: true), "A sentence starts"
            )
        }
        XCTAssertEqual(help("Run `make all`", caretBefore: "all"), .none)
        XCTAssertEqual(help("```\nlet a\n```", caretBefore: "a\n"), .none)
        XCTAssertEqual(help("---\ntitle: Trail\n---\n\nText", caretBefore: "Trail"), .none)
        XCTAssertEqual(help("See [map](https://example.org/map)", caretBefore: "org"), .none)
    }

    func testTheSettingTurnsOnlyTheCorrectionOff() {
        let wasOn = EditorPreferenceStore.correctsSpelling
        defer { EditorPreferenceStore.correctsSpelling = wasOn }
        EditorPreferenceStore.correctsSpelling = false
        let controller = EditingControlSupport.editor("Some words")
        controller.typingHelp.update()
        XCTAssertEqual(controller.textView.autocorrectionType, .no)
        XCTAssertEqual(controller.textView.spellCheckingType, .yes)
        XCTAssertEqual(controller.textView.autocapitalizationType, .sentences)
    }

    /// Exchanging the keyboard's settings would end an input method's composition.
    func testNothingChangesWhileTextIsMarked() {
        let controller = EditingControlSupport.editor("Run `make`", caretBefore: "Run")
        controller.typingHelp.update()
        let before = controller.textView.typingHelp
        controller.textView.selectedRange = NSRange(location: 7, length: 0)
        controller.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        controller.typingHelp.update()
        XCTAssertEqual(controller.textView.typingHelp, before)
        controller.textView.unmarkText()
        controller.typingHelp.update()
        XCTAssertEqual(controller.textView.typingHelp, .none)
    }

    func testACellFollowsItsOwnText() throws {
        let controller = EditingControlSupport.editor("| A | B |\n| --- | --- |\n| words | `code` |")
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        let words = try XCTUnwrap(controller.activeCellField)
        XCTAssertEqual(words.typingHelp, .prose(correctsSpelling: EditorPreferenceStore.correctsSpelling))
        controller.commitPendingInput()
        controller.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 1, editingOffset: 3)
        XCTAssertEqual(try XCTUnwrap(controller.activeCellField).typingHelp, .none)
        controller.cancelActiveCellEditor()
    }

    func testTheKeyboardsOwnChangesFitMarkdown() {
        func typed(
            _ text: String, over old: String = "", in source: String, prose: Bool, curls: Bool = true
        ) -> String? {
            let length = old.utf16.count
            return MarkdownTypingHelp.replacement(
                for: text, in: NSRange(location: source.utf16.count - length, length: length),
                of: source as NSString, isProse: prose, curlsApostrophes: curls
            )
        }
        XCTAssertEqual(typed(" ", in: "let a ", prose: false), " ", "The keyboard would write a period")
        XCTAssertNil(typed(" ", in: "let a", prose: false))
        XCTAssertNil(typed(" ", in: "The end ", prose: true))
        XCTAssertEqual(typed("don't", over: "dont", in: "I dont", prose: true), "don’t")
        XCTAssertNil(typed("don't", over: "dont", in: "I dont", prose: true, curls: false))
        XCTAssertNil(typed("the", over: "teh", in: "in teh", prose: true))
    }
}
