import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown block editing: toggles and indentation")
struct MarkdownBlockToggleEditTests {
    @Test("Toggles unchecked task list checkbox to completed")
    func togglesUncheckedTaskListCheckbox() throws {
        let text = "- [ ] Write product spec"
        let result = try #require(MarkdownBlockEditor.taskListCompletionEdit(
            text: text,
            characterLocation: 3
        ))

        #expect(result.replacementRange == NSRange(location: 3, length: 1))
        #expect(result.replacementString == "x")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Toggles completed task list checkbox to unchecked")
    func togglesCompletedTaskListCheckbox() throws {
        let text = "- [X] Write product spec"
        let result = try #require(MarkdownBlockEditor.taskListCompletionEdit(
            text: text,
            characterLocation: 4
        ))

        #expect(result.replacementRange == NSRange(location: 3, length: 1))
        #expect(result.replacementString == " ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Toggles tab-separated task list checkbox")
    func togglesTabSeparatedTaskListCheckbox() throws {
        let text = "-\t[ ]\tWrite product spec"
        let result = try #require(MarkdownBlockEditor.taskListCompletionEdit(
            text: text,
            characterLocation: 3
        ))

        #expect(result.replacementRange == NSRange(location: 3, length: 1))
        #expect(result.replacementString == "x")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Does not toggle task when clicking outside checkbox")
    func doesNotToggleTaskOutsideCheckbox() {
        let text = "- [ ] Write product spec"
        let result = MarkdownBlockEditor.taskListCompletionEdit(
            text: text,
            characterLocation: 8
        )

        #expect(result == nil)
    }

    @Test("Toggles task list checkbox from anywhere on the current line")
    func togglesTaskListCheckboxFromCurrentLine() throws {
        let text = "- [ ] Write product spec"
        let result = try #require(MarkdownBlockEditor.taskListCompletionEditOnLine(
            text: text,
            characterLocation: 14
        ))

        #expect(result.replacementRange == NSRange(location: 3, length: 1))
        #expect(result.replacementString == "x")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Indent starts a valid ordered sublist and preserves the caret, text and line endings")
    func indentUsesTheParentMarkerWidth() throws {
        let before = "99. Parent\r\n100. 子項\r\n101. Next"
        let expected = "99. Parent\r\n    1. 子項\r\n101. Next"
        let caret = (before as NSString).range(of: "子項").upperBound
        let edit = try #require(MarkdownBlockEditor.indentationEdit(
            text: before, selectedRange: NSRange(location: caret, length: 0), direction: .indent
        ))
        #expect((before as NSString)
            .replacingCharacters(in: edit.replacementRange, with: edit.replacementString) == expected)
        #expect(edit.selectedRangeAfterEdit.location == (expected as NSString).range(of: "子項").upperBound)
        #expect(MarkdownBlockEditor.indentationEdit(
            text: expected,
            selectedRange: edit.selectedRangeAfterEdit,
            direction: .indent
        ) == nil)
    }

    @Test("Indent moves an item's descendants and body together")
    func indentMovesTheEntireListItem() throws {
        let before = "- Parent\n- Item\n  wrapped\n  - Child\n    grandchild text\n- Next"
        let expected = "- Parent\n  - Item\n    wrapped\n    - Child\n      grandchild text\n- Next"
        let caret = (before as NSString).range(of: "Item").upperBound
        let edit = try #require(MarkdownBlockEditor.indentationEdit(
            text: before, selectedRange: NSRange(location: caret, length: 0), direction: .indent
        ))
        #expect((before as NSString)
            .replacingCharacters(in: edit.replacementRange, with: edit.replacementString) == expected)
        #expect(edit.selectedRangeAfterEdit.location == (expected as NSString).range(of: "Item").upperBound)
    }

    @Test("List indent leaves the selection start put on a preceding blank line")
    func indentDoesNotShiftCaretWhenFirstLineNotIndentable() throws {
        let text = "- Parent\n\n- Item"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 9, length: 7),
            direction: .indent
        ))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == "- Parent\n\n  - Item")
        #expect(result.selectedRangeAfterEdit.location == 9)
    }

    @Test("A first list item cannot become a child without a preceding sibling")
    func firstItemHasNoIndentTarget() {
        #expect(MarkdownBlockEditor.indentationEdit(
            text: "- Parent", selectedRange: NSRange(location: 3, length: 0), direction: .indent
        ) == nil)
    }

    @Test("Outdents a list item to its parent's marker column")
    func outdentsListItemAtInsertionPoint() throws {
        let text = "99. Parent\n    1. Child"
        let expected = "99. Parent\n1. Child"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: text.utf16.count, length: 0),
            direction: .outdent
        ))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == expected)
        #expect(result.selectedRangeAfterEdit == NSRange(location: expected.utf16.count, length: 0))
    }

    @Test("Indent moves selected siblings under their preceding item")
    func indentsSelectedListItemsTogether() throws {
        let text = "- Root\n- One\n- Two"
        let expected = "- Root\n  - One\n  - Two"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 11),
            direction: .indent
        ))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == expected)
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 13))
    }

    @Test("Indenting a selection that ends mid-line does not bleed into following text")
    func indentSelectionEndingMidLineDoesNotOverExtend() throws {
        let text = "- Root\n- One\n- Two\n- Three"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 9, length: 7),
            direction: .indent
        ))
        let edited = (text as NSString).replacingCharacters(
            in: result.replacementRange,
            with: result.replacementString
        ) as NSString
        #expect(edited.substring(with: result.selectedRangeAfterEdit) == "One\n  - T")
        #expect(edited.hasSuffix("- Three"))
    }

    @Test("Indents blockquote at insertion point")
    func indentsBlockquoteAtInsertionPoint() throws {
        let text = "> Quote"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 3, length: 0),
            direction: .indent
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 7))
        #expect(result.replacementString == "  > Quote")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Outdents indented blockquote at insertion point")
    func outdentsBlockquoteAtInsertionPoint() throws {
        let text = "  > Quote"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            direction: .outdent
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 9))
        #expect(result.replacementString == "> Quote")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Indents selected CRLF list items without changing line endings")
    func indentsSelectedCRLFListItems() throws {
        let text = "- Root\r\n- One\r\n- Two"
        let expected = "- Root\r\n  - One\r\n  - Two"
        let result = try #require(MarkdownBlockEditor.indentationEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 12),
            direction: .indent
        ))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == expected)
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 14))
    }

    @Test("Converts paragraph line to heading")
    func convertsParagraphLineToHeading() throws {
        let text = "Title"
        let result = try #require(MarkdownBlockEditor.headingEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0),
            level: 1
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 5))
        #expect(result.replacementString == "# Title")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 0))
    }

    @Test("Changes existing heading level")
    func changesExistingHeadingLevel() throws {
        let text = "# Title"
        let result = try #require(MarkdownBlockEditor.headingEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0),
            level: 2
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 7))
        #expect(result.replacementString == "## Title")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Removes heading marker when level is zero")
    func removesHeadingMarker() throws {
        let text = "## Title"
        let result = try #require(MarkdownBlockEditor.headingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            level: 0
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "Title")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Wraps selected lines in fenced code block")
    func wrapsSelectedLinesInFencedCodeBlock() throws {
        let text = "let x = 1\nprint(x)"
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 18)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 18))
        #expect(result.replacementString == "```\nlet x = 1\nprint(x)\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 18))
    }

    @Test("Inserts empty fenced code block at insertion point")
    func insertsEmptyFencedCodeBlockAtInsertionPoint() throws {
        let text = "Before"
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "\n```\n\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 11, length: 0))
    }

    @Test("Removes fenced code block around selected content")
    func removesFencedCodeBlockAroundSelectedContent() throws {
        let text = "```\nlet x = 1\n```"
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 9)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 17))
        #expect(result.replacementString == "let x = 1")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 9))
    }

    @Test("Removes a tilde-fenced code block")
    func removesTildeFencedCodeBlock() throws {
        let text = "~~~\nlet x = 1\n~~~"
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 9)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 17))
        #expect(result.replacementString == "let x = 1")
    }

    @Test("Removes a fenced code block whose info string has non-word characters")
    func removesFencedCodeBlockWithSymbolInfoString() throws {
        let text = "```c++\nint x;\n```"
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 6)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 17))
        #expect(result.replacementString == "int x;")
    }

    @Test("Wraps selected lines in math block")
    func wrapsSelectedLinesInMathBlock() throws {
        let text = "E=mc^2"
        let result = try #require(MarkdownBlockEditor.mathBlockEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 6)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 6))
        #expect(result.replacementString == "$$\nE=mc^2\n$$")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 6))
    }

    @Test("Inserts empty math block at insertion point")
    func insertsEmptyMathBlockAtInsertionPoint() throws {
        let text = "Before"
        let result = try #require(MarkdownBlockEditor.mathBlockEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "\n$$\n\n$$")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Inserts thematic break on its own line")
    func insertsThematicBreakOnItsOwnLine() throws {
        let text = "Intro"
        let result = try #require(MarkdownBlockEditor.thematicBreakEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "\n---\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Inserts thematic break using CRLF line endings")
    func insertsThematicBreakUsingCRLFLineEndings() throws {
        let text = "Intro\r\nNext"
        let result = try #require(MarkdownBlockEditor.thematicBreakEdit(
            text: text,
            selectedRange: NSRange(location: 11, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 11, length: 0))
        #expect(result.replacementString == "\r\n---\r\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 18, length: 0))
    }

    @Test("Replaces selected lines with thematic break")
    func replacesSelectedLinesWithThematicBreak() throws {
        let text = "Intro\nreplace me\nOutro"
        let result = try #require(MarkdownBlockEditor.thematicBreakEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 10)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 11))
        #expect(result.replacementString == "---\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Wraps paragraph line as blockquote")
    func wrapsParagraphLineAsBlockquote() throws {
        let text = "Quote this"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 10))
        #expect(result.replacementString == "> Quote this")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 8, length: 0))
    }

    @Test("Wraps selected lines as blockquote")
    func wrapsSelectedLinesAsBlockquote() throws {
        let text = "One\nTwo"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 7))
        #expect(result.replacementString == "> One\n> Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 9))
    }

    @Test("Removes blockquote marker from selected quoted lines")
    func removesBlockquoteMarkersFromSelectedQuotedLines() throws {
        let text = "> One\n> Two"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 11)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 11))
        #expect(result.replacementString == "One\nTwo")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 7))
    }

    @Test("Removes tab-separated blockquote marker from selected quoted line")
    func removesTabSeparatedBlockquoteMarkerFromSelectedLine() throws {
        let text = ">\tOne"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 5)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 5))
        #expect(result.replacementString == "One")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 3))
    }

    @Test("Removes indented blockquote marker from selected quoted line")
    func removesIndentedBlockquoteMarkerFromSelectedLine() throws {
        let text = "  > Quote"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 9)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 9))
        #expect(result.replacementString == "Quote")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 5))
    }

    @Test("Wraps selected CRLF lines as blockquote without changing line endings")
    func wrapsSelectedCRLFLinesAsBlockquote() throws {
        let text = "One\r\nTwo"
        let result = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "> One\r\n> Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 10))
    }

    @Test("Wraps paragraph line as unordered list item")
    func wrapsParagraphLineAsUnorderedListItem() throws {
        let text = "Buy milk"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "- Buy milk")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Wraps selected lines as unordered list items")
    func wrapsSelectedLinesAsUnorderedListItems() throws {
        let text = "One\nTwo"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 7))
        #expect(result.replacementString == "- One\n- Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 9))
    }

    @Test("Block toggles keep the post-edit selection in bounds for a whole-buffer selection")
    func blockToggleWholeBufferSelectionStaysInBounds() throws {
        // A whole-buffer selection used to produce an out-of-bounds selection
        // (length counted the start shift twice), which the structured-edit apply
        // path rejects — silently dropping the entire toggle. The post-edit
        // selection must stay within the edited document.
        let text = "hello"
        let full = NSRange(location: 0, length: 5)
        let cases: [(String, MarkdownBlockEdit?)] = [
            ("unordered", MarkdownBlockEditor.unorderedListEdit(text: text, selectedRange: full)),
            ("ordered", MarkdownBlockEditor.orderedListEdit(text: text, selectedRange: full)),
            ("task", MarkdownBlockEditor.taskListEdit(text: text, selectedRange: full)),
            ("blockquote", MarkdownBlockEditor.blockquoteEdit(text: text, selectedRange: full)),
            ("heading", MarkdownBlockEditor.headingEdit(text: text, selectedRange: full, level: 1)),
        ]
        for (name, edit) in cases {
            let e = try #require(edit, "\(name) produced no edit")
            let editedLength = (text as NSString).length - e.replacementRange.length + (e.replacementString as NSString)
                .length
            let sel = e.selectedRangeAfterEdit
            #expect(
                sel.location >= 0 && sel.location + sel.length <= editedLength,
                "\(name): selection \(sel) is out of bounds for edited length \(editedLength)"
            )
        }
    }

    @Test("Removes unordered list markers from selected list items")
    func removesUnorderedListMarkersFromSelectedListItems() throws {
        let text = "- One\n- Two"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 11)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 11))
        #expect(result.replacementString == "One\nTwo")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 7))
    }

    @Test("Removes tab-separated unordered list marker from selected list item")
    func removesTabSeparatedUnorderedListMarkerFromSelectedItem() throws {
        let text = "-\tOne"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 5)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 5))
        #expect(result.replacementString == "One")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 3))
    }

    @Test("Removes indented unordered list marker from selected list item")
    func removesIndentedUnorderedListMarkerFromSelectedItem() throws {
        let text = "  - Child"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 9)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 9))
        #expect(result.replacementString == "Child")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 5))
    }

    @Test("Wraps selected CRLF lines as unordered list items without changing line endings")
    func wrapsSelectedCRLFLinesAsUnorderedListItems() throws {
        let text = "One\r\nTwo"
        let result = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "- One\r\n- Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 10))
    }

    @Test("Wraps paragraph line as task list item")
    func wrapsParagraphLineAsTaskListItem() throws {
        let text = "Buy milk"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "- [ ] Buy milk")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Converts unordered list items to task list items")
    func convertsUnorderedListItemsToTaskListItems() throws {
        let text = "- One\n- Two"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 11)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 11))
        #expect(result.replacementString == "- [ ] One\n- [ ] Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 15))
    }

    @Test("Task formatting leaves a selected ordered marker selected")
    func taskFormattingPreservesSelectionBeforeTheCheckbox() throws {
        let selection = NSRange(location: 0, length: 1)
        let edit = try #require(MarkdownBlockEditor.taskListEdit(text: "7) Item", selectedRange: selection))
        #expect(edit.replacementString == "7) [ ] Item")
        #expect(edit.selectedRangeAfterEdit == selection)
    }

    @Test("Converts insertion point inside unordered item to task item preserving cursor content offset")
    func convertsUnorderedItemAtInsertionPointToTaskItem() throws {
        let text = "- Buy milk"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 10))
        #expect(result.replacementString == "- [ ] Buy milk")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Converting an indented bullet to a task keeps its indentation")
    func convertsIndentedBulletToTaskPreservingIndentation() throws {
        let text = "  - Nested"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 10))
        #expect(result.replacementString == "  - [ ] Nested")
    }

    @Test("Mixed selection of a task item and a plain line marks only the plain line, never double-checkboxing")
    func taskListMixedSelectionLeavesExistingTaskUntouched() throws {
        let text = "- [ ] done\nplain"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 16)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 16))
        #expect(result.replacementString == "- [ ] done\n- [ ] plain")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 22))
    }

    @Test("Mixed selection with the existing task item first keeps a stable caret and no double checkbox")
    func taskListMixedSelectionTaskFirstKeepsCaret() throws {
        let text = "- [x] done\n- bullet"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 19)
        ))

        #expect(result.replacementString == "- [x] done\n- [ ] bullet")
        // The first (already-task) line is untouched, so the selection start does
        // not shift; only the trailing inserted `[ ] ` (4) grows the selection.
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 23))
    }

    @Test("Removes task list markers from selected task list items")
    func removesTaskListMarkersFromSelectedItems() throws {
        let text = "- [ ] One\n- [x] Two"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 19)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 19))
        #expect(result.replacementString == "One\nTwo")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 7))
    }

    @Test("Wraps selected CRLF lines as task list items without changing line endings")
    func wrapsSelectedCRLFLinesAsTaskListItems() throws {
        let text = "One\r\nTwo"
        let result = try #require(MarkdownBlockEditor.taskListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "- [ ] One\r\n- [ ] Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 14))
    }

    @Test("Wraps paragraph line as ordered list item")
    func wrapsParagraphLineAsOrderedListItem() throws {
        let text = "Buy milk"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "1. Buy milk")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Wraps selected lines as ordered list items")
    func wrapsSelectedLinesAsOrderedListItems() throws {
        let text = "One\nTwo"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 7))
        #expect(result.replacementString == "1. One\n2. Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 10))
    }

    @Test("Removes ordered list markers from selected list items")
    func removesOrderedListMarkersFromSelectedListItems() throws {
        let text = "1. One\n2. Two"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 13)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 13))
        #expect(result.replacementString == "One\nTwo")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 7))
    }

    @Test("Removes tab-separated ordered list marker from selected list item")
    func removesTabSeparatedOrderedListMarkerFromSelectedItem() throws {
        let text = "1.\tOne"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 6)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 6))
        #expect(result.replacementString == "One")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 3))
    }

    @Test("Removes indented ordered list marker from selected list item")
    func removesIndentedOrderedListMarkerFromSelectedItem() throws {
        let text = "  1. Child"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 10)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 10))
        #expect(result.replacementString == "Child")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 5))
    }

    @Test("Wraps selected CRLF lines as ordered list items without changing line endings")
    func wrapsSelectedCRLFLinesAsOrderedListItems() throws {
        let text = "One\r\nTwo"
        let result = try #require(MarkdownBlockEditor.orderedListEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 8))
        #expect(result.replacementString == "1. One\r\n2. Two")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 11))
    }
}
