import XCTest
@testable import HiMarkdowniOS
@testable import MarkdownRender

/// What the controls show for the text at the caret, and the commands that
/// only they have.
@MainActor
final class EditingStateTests: XCTestCase {
    private func state(_ source: String, caretBefore text: String? = nil) -> EditingState {
        EditingControlSupport.editor(source, caretBefore: text).editingState()
    }

    func testTheKindOfLineIsMarked() {
        XCTAssertEqual(state("## Trail\n\nbody", caretBefore: "Trail").headingLevel, 2)
        XCTAssertEqual(state("Trail\n=====\n\nbody", caretBefore: "Trail").headingLevel, 1)
        XCTAssertEqual(state("- item\n", caretBefore: "item").list, .bulletedList)
        XCTAssertEqual(state("1. item\n", caretBefore: "item").list, .numberedList)
        XCTAssertEqual(state("- [x] done\n", caretBefore: "done").list, .taskList)
        XCTAssertTrue(state("> quoted\n", caretBefore: "quoted").isActive(.quote))
        XCTAssertTrue(state("```\nlet a\n```\n", caretBefore: "let").isActive(.codeStyle))
        XCTAssertTrue(state("just text\n", caretBefore: "text").isActive(.body))
        XCTAssertFalse(state("# Trail", caretBefore: "Trail").isActive(.body))
    }

    func testTheStylesOfTheWordsAreMarked() {
        XCTAssertEqual(state("a **bold** b", caretBefore: "bold").inlineStyles, [.bold])
        XCTAssertEqual(state("a *italic* b", caretBefore: "italic").inlineStyles, [.italic])
        XCTAssertEqual(state("a `coded` b", caretBefore: "coded").inlineStyles, [.code])
        XCTAssertEqual(state("a ~~gone~~ b", caretBefore: "gone").inlineStyles, [.strikethrough])
        XCTAssertEqual(state("a ==lit== b", caretBefore: "lit").inlineStyles, [.highlight])
        XCTAssertEqual(state("a <u>lined</u> b", caretBefore: "lined").inlineStyles, [.underline])
        XCTAssertEqual(state("**bold _and italic_**", caretBefore: "italic").inlineStyles, [.bold, .italic])
        XCTAssertEqual(state("just plain words", caretBefore: "plain").inlineStyles, [])
    }

    func testAStyleChosenBeforeTypingIsMarked() {
        let editor = EditingControlSupport.editor("Intro\n\n")
        editor.perform(.bold)
        editor.perform(.italic)
        XCTAssertEqual(editor.editingState().inlineStyles, [.bold, .italic])
    }

    func testCodeOffersOnlyWhatWorksInCode() {
        let prose = state("Prose\n\n```\nlet a\n```\n", caretBefore: "ose")
        let code = state("Prose\n\n```\nlet a\n```\n", caretBefore: "let")
        for action in [EditingAction.heading(1), .bold, .taskList, .link, .table, .quote] {
            XCTAssertTrue(prose.allows(action), "\(action)")
            XCTAssertFalse(code.allows(action), "\(action)")
        }
        XCTAssertTrue(code.allows(.codeStyle), "The code block can be taken apart again")
        XCTAssertTrue(code.allows(.body))
        XCTAssertFalse(prose.allows(.indent), "Only a list has levels")
        XCTAssertTrue(state("- one\n- two", caretBefore: "two").allows(.indent))
    }

    func testBodyTakesEveryLineStyleOff() {
        for source in ["# Trail map", "- Trail map", "3. Trail map", "- [ ] Trail map", "> Trail map",
                       "> - Trail map", "```\nTrail map\n```"] {
            let editor = EditingControlSupport.editor(source, caretBefore: "map")
            editor.perform(.body)
            XCTAssertEqual(
                editor.source.trimmingCharacters(in: .newlines), "Trail map", "from \(source.debugDescription)"
            )
            XCTAssertTrue(editor.editingState().isActive(.body))
        }
    }

    func testAFormulaGoesIntoTheLineOrOntoItsOwn() {
        let inline = EditingControlSupport.editor("The area is ")
        inline.perform(.math)
        inline.textView.insertText("x")
        XCTAssertEqual(inline.source, "The area is $x$")

        let block = EditingControlSupport.editor("")
        block.perform(.math)
        block.textView.insertText("x")
        XCTAssertEqual(block.source, "$$\nx\n$$")
    }

    func testAFootnoteContinuesInItsNote() {
        let editor = EditingControlSupport.editor("The trail is open.")
        editor.perform(.footnote)
        editor.textView.insertText("Since May.")
        XCTAssertEqual(editor.source, "The trail is open.[^1]\n\n[^1]: Since May.")
        editor.textView.undoManager?.undo()
        editor.textView.undoManager?.undo()
        XCTAssertEqual(editor.source, "The trail is open.")
    }

    func testNotesCountAgainWhenAnEarlierReferenceIsWritten() throws {
        let source = "One. Two.[^b]\n\n[^a]: Of the first.\n[^b]: Of the second."
        let editor = EditingControlSupport.editor(source)
        func number(at text: String) throws -> String? {
            let place = (editor.source as NSString).range(of: text).location
            let value = editor.textView.textStorage.attribute(
                .hiMarkdownInlineImageGlyph, at: place, effectiveRange: nil
            )
            guard case .text(let number) = (value as? MarkdownInlineImageGlyph)?.artwork else { return nil }
            return number.string
        }
        XCTAssertEqual(try number(at: "[^b]\n"), "1")
        XCTAssertEqual(try number(at: "[^b]:"), "1")
        XCTAssertNil(try number(at: "[^a]:"), "nothing refers to it")

        editor.textView.selectedRange = NSRange(location: 4, length: 0)
        editor.textView.insertText("[^a]")
        editor.textView.selectedRange = NSRange(location: 1, length: 0)
        editor.applyRendering(preservingSelection: true)
        XCTAssertEqual(try number(at: "[^a] "), "1")
        XCTAssertEqual(try number(at: "[^b]\n"), "2")
        XCTAssertEqual(try number(at: "[^a]:"), "1")
        XCTAssertEqual(try number(at: "[^b]:"), "2")
    }

    func testUnderlineWritesItsTagAndTakesItOff() {
        let editor = EditingControlSupport.editor("one word here")
        editor.textView.selectedRange = NSRange(location: 4, length: 4)
        editor.perform(.underline)
        XCTAssertEqual(editor.source, "one <u>word</u> here")
        editor.perform(.underline)
        XCTAssertEqual(editor.source, "one word here")
    }
}
