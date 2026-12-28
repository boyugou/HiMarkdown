import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown block editing")
struct MarkdownBlockEditTests {
    @Test("Continues unordered list item on return")
    func continuesUnorderedListItemOnReturn() throws {
        let text = "- First item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 0))
        #expect(result.replacementString == "\n- ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Continues tab-separated unordered list item on return")
    func continuesTabSeparatedUnorderedListItemOnReturn() throws {
        let text = "-\tFirst item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 0))
        #expect(result.replacementString == "\n- ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Preserves indentation when continuing unordered list item")
    func preservesIndentationForNestedUnorderedListItem() throws {
        let text = "  - Nested item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 15, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "\n  - ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 20, length: 0))
    }

    @Test("Continues task list item as unchecked task on return")
    func continuesTaskListItemOnReturn() throws {
        let text = "- [x] Completed item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 20, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 20, length: 0))
        #expect(result.replacementString == "\n- [ ] ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Continues tab-separated task list item on return")
    func continuesTabSeparatedTaskListItemOnReturn() throws {
        let text = "-\t[x]\tCompleted item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 20, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 20, length: 0))
        #expect(result.replacementString == "\n- [ ] ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Exits empty task list item on return")
    func exitsEmptyTaskListItemOnReturn() throws {
        let text = "- [ ] "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 6))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Exits empty ordered list item on a later line on return")
    func exitsEmptyOrderedListItemOnLaterLine() throws {
        // Regression: an empty item that is not the document's first line must
        // exit the list, not keep emitting the next number (1. 2. 3. …).
        let text = "1. apple\n2. "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 3))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Exits empty unordered list item on a later line on return")
    func exitsEmptyUnorderedListItemOnLaterLine() throws {
        let text = "- apple\n- "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 10, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 2))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Exiting a rich-text container puts the next keystroke in a separate Markdown paragraph")
    func paragraphBoundariesAfterContainerExit() throws {
        for ending in ["\n", "\r\n", "\r"] {
            for marker in ["- ", "1. ", "- [ ] ", "> ", "  >\t"] {
                let preceding = marker + "First" + ending
                let empty = preceding + marker
                let caret = NSRange(location: empty.utf16.count, length: 0)
                let enter = try #require(MarkdownBlockEditor.returnEdit(text: empty, selectedRange: caret))
                let typed = NSMutableString(string: empty)
                typed.replaceCharacters(in: enter.replacementRange, with: enter.replacementString)
                typed.insert("Next", at: enter.selectedRangeAfterEdit.location)
                #expect(typed as String == preceding + ending + "Next")

                let filled = empty + "Next"
                let backspace = try #require(
                    MarkdownBlockEditor.listMarkerBackspaceEdit(text: filled, selectedRange: caret)
                        ?? MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(text: filled, selectedRange: caret)
                )
                let unmarked = (filled as NSString).replacingCharacters(
                    in: backspace.replacementRange,
                    with: backspace.replacementString
                )
                #expect(unmarked == preceding + ending + "Next")
                #expect(backspace.selectedRangeAfterEdit == enter.selectedRangeAfterEdit)
            }
        }
    }

    @Test("Outdents empty nested list item on a later line on return")
    func outdentsEmptyNestedListItemOnLaterLine() throws {
        // An empty nested item outdents one level rather than exiting outright.
        let text = "1. apple\n  2. "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 14, length: 0)
        ))
        // Removes one indent unit; the marker stays.
        #expect(result.replacementString == "")
        #expect(result.replacementRange.location == 9)
        #expect(result.replacementRange.length == 2)
    }

    @Test("Return in a nested blockquote continues at the same depth")
    func returnInNestedQuoteContinuesAtDepth() throws {
        let text = "> > foo\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))
        #expect(result.replacementString == "\n> > ")
    }

    @Test("Return in a quoted list item continues the list inside the quote")
    func returnInQuotedListItemContinuesQuotedList() throws {
        let unordered = try #require(MarkdownBlockEditor.returnEdit(
            text: "> - item\n",
            selectedRange: NSRange(location: 8, length: 0)
        ))
        #expect(unordered.replacementString == "\n> - ")

        let ordered = try #require(MarkdownBlockEditor.returnEdit(
            text: "> 1. one\n",
            selectedRange: NSRange(location: 8, length: 0)
        ))
        #expect(ordered.replacementString == "\n> 2. ")
    }

    @Test("Return on an empty nested quote line outdents one level per press")
    func returnOnEmptyNestedQuoteOutdentsOneLevel() throws {
        let nested = try #require(MarkdownBlockEditor.returnEdit(
            text: "> > \n",
            selectedRange: NSRange(location: 4, length: 0)
        ))
        #expect(nested.replacementRange == NSRange(location: 2, length: 2))
        #expect(nested.replacementString == "")
        #expect(nested.selectedRangeAfterEdit == NSRange(location: 2, length: 0))

        let single = try #require(MarkdownBlockEditor.returnEdit(
            text: "> \n",
            selectedRange: NSRange(location: 2, length: 0)
        ))
        #expect(single.replacementRange == NSRange(location: 0, length: 2))
        #expect(single.replacementString == "")
    }

    @Test("Return on an empty quoted list item peels the list marker first")
    func returnOnEmptyQuotedListItemPeelsListMarker() throws {
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: "> - \n",
            selectedRange: NSRange(location: 4, length: 0)
        ))
        #expect(result.replacementRange == NSRange(location: 2, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Backspace at blockquote content start removes the marker as a unit")
    func backspaceAtQuoteContentStartRemovesMarker() throws {
        // Deleting just the concealed space would yield `>quote` — still a
        // quote, so the press is a visual no-op in rendered mode.
        let edit = try #require(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: "> quote\n",
            selectedRange: NSRange(location: 2, length: 0)
        ))
        #expect(edit.replacementRange == NSRange(location: 0, length: 2))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Backspace at nested blockquote content start outdents one level")
    func backspaceAtNestedQuoteContentStartOutdentsOneLevel() throws {
        let edit = try #require(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: "> > quote\n",
            selectedRange: NSRange(location: 4, length: 0)
        ))
        #expect(edit.replacementRange == NSRange(location: 2, length: 2))
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Backspace at heading content start removes the ATX prefix")
    func backspaceAtHeadingContentStartRemovesPrefix() throws {
        let edit = try #require(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: "## Head\n",
            selectedRange: NSRange(location: 3, length: 0)
        ))
        #expect(edit.replacementRange == NSRange(location: 0, length: 3))
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Backspace at a heading in a quote or a list item keeps the outer markers", arguments: [
        ("> ## Head\n", 5, 2), ("- # Head\n", 4, 2), ("  10. ## Head\n", 9, 6), ("> - # Head\n", 6, 4),
    ])
    func backspaceAtNestedHeadingRemovesItsPrefix(text: String, caret: Int, start: Int) throws {
        let edit = try #require(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: text, selectedRange: NSRange(location: caret, length: 0)
        ))
        #expect(edit.replacementRange == NSRange(location: start, length: caret - start))
        #expect(edit.replacementString == "")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: start, length: 0))
    }

    @Test("Quote/heading marker backspace declines away from the content start")
    func quoteOrHeadingMarkerBackspaceDeclinesElsewhere() {
        #expect(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: "> quote\n",
            selectedRange: NSRange(location: 4, length: 0)
        ) == nil)
        #expect(MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
            text: "#tag here\n",
            selectedRange: NSRange(location: 1, length: 0)
        ) == nil)
    }

    @Test("Paragraph break consumes the space the caret split at")
    func paragraphBreakConsumesFollowingSpace() throws {
        // "# Heading| tail" must yield "# Heading\n\ntail", not "\n\n tail".
        let text = "# Heading tail"
        let result = try #require(MarkdownBlockEditor.paragraphBreakReturnEdit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0)
        ))
        #expect(result.replacementRange == NSRange(location: 9, length: 1))
        #expect(result.replacementString == "\n\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 11, length: 0))
    }

    @Test("Return at the start of a list item pushes the item down instead of continuing")
    func returnAtListItemStartDoesNotContinueList() {
        // Continuing from a caret before the marker would insert the new
        // marker ahead of the existing one (`\n- - foo`). Falling through to
        // the default newline pushes the item down (`\n- foo`).
        let result = MarkdownBlockEditor.returnEdit(
            text: "- foo\n",
            selectedRange: NSRange(location: 0, length: 0)
        )
        #expect(result == nil)
    }

    @Test("Return inside a list marker does not continue the list")
    func returnInsideListMarkerDoesNotContinueList() {
        // Caret between `-` and the space: continuation would produce
        // `-\n- foo` (a stray dash line above the item).
        let result = MarkdownBlockEditor.returnEdit(
            text: "- foo\n",
            selectedRange: NSRange(location: 1, length: 0)
        )
        #expect(result == nil)
    }

    @Test("Return at the start of an ordered item or quote does not continue")
    func returnAtOrderedItemOrQuoteStartDoesNotContinue() {
        #expect(MarkdownBlockEditor.returnEdit(
            text: "1. one\n",
            selectedRange: NSRange(location: 0, length: 0)
        ) == nil)
        #expect(MarkdownBlockEditor.returnEdit(
            text: "> quote\n",
            selectedRange: NSRange(location: 0, length: 0)
        ) == nil)
    }

    @Test("Code block command inserts configured default language")
    func codeBlockEditUsesConfiguredDefaultLanguage() throws {
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: "",
            selectedRange: NSRange(location: 0, length: 0),
            defaultLanguage: "swift"
        ))

        #expect(result.replacementString == "```swift\n\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Code block command wraps selected lines with configured default language")
    func codeBlockEditWrapsSelectionWithConfiguredDefaultLanguage() throws {
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: "let value = 1\n",
            selectedRange: NSRange(location: 0, length: 14),
            defaultLanguage: "swift"
        ))

        #expect(result.replacementString == "```swift\nlet value = 1\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 13))
    }

    @Test("Code block command ignores unsafe default language")
    func codeBlockEditIgnoresUnsafeDefaultLanguage() throws {
        let result = try #require(MarkdownBlockEditor.fencedCodeEdit(
            text: "",
            selectedRange: NSRange(location: 0, length: 0),
            defaultLanguage: "swift bad"
        ))

        #expect(result.replacementString == "```\n\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 0))
    }

    @Test("Continues definition description on return")
    func continuesDefinitionDescriptionOnReturn() throws {
        let text = "Term\n: Definition"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 17, length: 0))
        #expect(result.replacementString == "\n: ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 20, length: 0))
    }

    @Test("Exits empty definition description on return")
    func exitsEmptyDefinitionDescriptionOnReturn() throws {
        let text = "Term\n: "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Continues ordered list item with incremented number on return")
    func continuesOrderedListItemOnReturn() throws {
        let text = "9. Existing item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 16, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 16, length: 0))
        #expect(result.replacementString == "\n10. ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 21, length: 0))
    }

    @Test("Splits unordered list item without duplicating following space")
    func splitsUnorderedListItemWithoutDuplicatingFollowingSpace() throws {
        let text = "- First item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 1))
        #expect(result.replacementString == "\n- ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Splits ordered list item without duplicating following tab")
    func splitsOrderedListItemWithoutDuplicatingFollowingTab() throws {
        let text = "1. First\titem"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 1))
        #expect(result.replacementString == "\n2. ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 0))
    }

    @Test("Continues tab-separated ordered list item on return")
    func continuesTabSeparatedOrderedListItemOnReturn() throws {
        let text = "9.\tExisting item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 16, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 16, length: 0))
        #expect(result.replacementString == "\n10. ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 21, length: 0))
    }

    @Test("Continues list item with CRLF when document uses CRLF")
    func preservesCRLFWhenContinuingListItem() throws {
        let text = "Intro\r\n- Existing item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 22, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 22, length: 0))
        #expect(result.replacementString == "\r\n- ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 26, length: 0))
    }

    @Test("Continues blockquote on return")
    func continuesBlockquoteOnReturn() throws {
        let text = "> Quoted text"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 13, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "\n> ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Splits blockquote without duplicating following space")
    func splitsBlockquoteWithoutDuplicatingFollowingSpace() throws {
        let text = "> First item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 1))
        #expect(result.replacementString == "\n> ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Preserves indentation when continuing blockquote")
    func preservesIndentationForBlockquote() throws {
        let text = "  > Nested quote"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 16, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 16, length: 0))
        #expect(result.replacementString == "\n  > ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 21, length: 0))
    }

    @Test("Exits empty tab-separated blockquote on return")
    func exitsEmptyTabSeparatedBlockquoteOnReturn() throws {
        let text = ">\t"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Exits unordered list when current item is empty")
    func exitsEmptyUnorderedListItemOnReturn() throws {
        let text = "- "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Exits blockquote when current quote is empty")
    func exitsEmptyBlockquoteOnReturn() throws {
        let text = "> "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 0, length: 0))
    }

    @Test("Preserves four-space indentation when continuing unordered list item")
    func preservesFourSpaceIndentationForNestedUnorderedListItem() throws {
        let text = "    - Deep item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 15, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "\n    - ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 22, length: 0))
    }

    @Test("Preserves indentation when continuing task list item")
    func preservesIndentationForNestedTaskListItem() throws {
        let text = "  - [x] Nested task"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 19, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 19, length: 0))
        #expect(result.replacementString == "\n  - [ ] ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 28, length: 0))
    }

    @Test("Preserves indentation and increments number for nested ordered list item")
    func preservesIndentationForNestedOrderedListItem() throws {
        let text = "   1. Nested item"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 17, length: 0))
        #expect(result.replacementString == "\n   2. ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 24, length: 0))
    }

    @Test("Outdents empty nested unordered list item one level on return")
    func outdentsEmptyNestedUnorderedListItemOnReturn() throws {
        let text = "  - "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Outdents empty nested ordered list item one level on return")
    func outdentsEmptyNestedOrderedListItemOnReturn() throws {
        let text = "1. Parent\n   1. "
        let expected = "1. Parent\n1. "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: text.utf16.count, length: 0)
        ))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == expected)
        #expect(result.selectedRangeAfterEdit == NSRange(location: expected.utf16.count, length: 0))
    }

    @Test("Outdents empty nested task list item one level on return")
    func outdentsEmptyNestedTaskListItemOnReturn() throws {
        let text = "  - [ ] "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Outdents single-space nested empty list item on return")
    func outdentsSingleSpaceNestedEmptyListItemOnReturn() throws {
        let text = " - "
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 3, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 0, length: 1))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Returns nil in a non-list paragraph")
    func returnsNilInNonListParagraph() {
        let text = "Just a plain paragraph"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 22, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Backspace at a quoted task label removes its marker without leaving the quote")
    func backspaceAtQuotedTaskLabelKeepsTheQuote() throws {
        let source = "> 7) [x] Label"
        let start = (source as NSString).range(of: "Label").location
        let edit = try #require(MarkdownBlockEditor.listMarkerBackspaceEdit(
            text: source,
            selectedRange: NSRange(location: start, length: 0)
        ))
        #expect((source as NSString)
            .replacingCharacters(in: edit.replacementRange, with: edit.replacementString) == "> Label")
        #expect(edit.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Returns nil for non-list paragraphs")
    func returnsNilForParagraphs() {
        let text = "Plain paragraph"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 15, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Returns nil for selected text")
    func returnsNilForSelectedText() {
        let text = "- First item"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 5)
        )

        #expect(result == nil)
    }
}

/// Toggle commands must recognize every line the PARSER recognizes
/// (unbounded list indent) and never double-mark: an unrecognized line
/// flipped the whole selection to ADD and prefixed marked lines again.
@Suite struct MarkdownListToggleDepthTests {
    @Test("Un-listing a deep nested selection removes every marker")
    func deepNestedUnlist() throws {
        let text = "- a\n  - b\n    - c\n"
        let edit = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        // The whole prefix including indentation strips — leaving 4-space
        // indentation would turn the deep lines into indented code.
        #expect(result == "a\nb\nc\n")
    }

    @Test("Task toggle on a deep nested selection removes every checkbox")
    func deepNestedTaskUntoggle() throws {
        let text = "- [ ] a\n  - [ ] b\n    - [ ] c\n"
        let edit = try #require(MarkdownBlockEditor.taskListEdit(
            text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(!result.contains("- [ ] - [ ]"), "no double checkbox: \(result)")
        #expect(result == "a\nb\nc\n")
    }

    @Test("Mixed selection adds markers only to unmarked lines")
    func mixedSelectionAddsOnlyWhereMissing() throws {
        let text = "- a\nplain\n"
        let edit = try #require(MarkdownBlockEditor.unorderedListEdit(
            text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result == "- a\n- plain\n", "no double marker: \(result)")
    }

    @Test("Quote unwrap across a blank separator removes instead of deepening")
    func quoteUnwrapAcrossBlank() throws {
        let text = "> a\n\n> b\n"
        let edit = try #require(MarkdownBlockEditor.blockquoteEdit(
            text: text, selectedRange: NSRange(location: 0, length: (text as NSString).length)
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result == "a\n\nb\n", "unwraps, never deepens: \(result)")
    }
}

/// Heading commands on a setext heading convert the underline with the
/// content line — emitting only the ATX marker orphaned `-----` into a
/// thematic break.
@Suite struct MarkdownSetextHeadingEditTests {
    @Test func dashUnderlineConvertsWithTheContentLine() throws {
        let text = "Title\n-----\nbody\n"
        let edit = try #require(MarkdownBlockEditor.headingEdit(
            text: text, selectedRange: NSRange(location: 2, length: 0), level: 3
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result == "### Title\nbody\n")
    }

    @Test func equalsUnderlineConvertsToo() throws {
        let text = "Title\n=====\n"
        let edit = try #require(MarkdownBlockEditor.headingEdit(
            text: text, selectedRange: NSRange(location: 2, length: 0), level: 0
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result == "Title\n")
    }

    @Test func thematicBreakAfterBlankLineIsNotConsumed() throws {
        // `---` after a BLANK line is a thematic break, not an underline;
        // headingEdit on the blank line must not eat it. (Heading commands
        // on a blank line insert the marker on that line only.)
        let text = "para\n\n---\n"
        let edit = try #require(MarkdownBlockEditor.headingEdit(
            text: text, selectedRange: NSRange(location: 5, length: 0), level: 2
        ))
        let result = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(result.contains("---"), "the thematic break survives: \(result)")
    }
}
