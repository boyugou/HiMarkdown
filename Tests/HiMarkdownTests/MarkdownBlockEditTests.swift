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

    @Test("Does not continue a list marker that is literal code inside a fence")
    func doesNotContinueListMarkerInsideFencedCode() {
        // `- item` is verbatim code inside the open fence; Return must insert a
        // plain newline (nil edit), not auto-continue a list that isn't there.
        let text = "```\n- item\n```"
        let caret = NSRange(location: 10, length: 0) // end of "- item"
        #expect(MarkdownBlockEditor.returnEdit(text: text, selectedRange: caret) == nil)
    }

    @Test("Does not continue a blockquote marker that is literal code inside a fence")
    func doesNotContinueQuoteMarkerInsideFencedCode() {
        let text = "```\n> quoted\n```"
        let caret = NSRange(location: 12, length: 0) // end of "> quoted"
        #expect(MarkdownBlockEditor.returnEdit(text: text, selectedRange: caret) == nil)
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

    @Test("Return on blank line before closing code fence exits fenced code block")
    func returnOnBlankLineBeforeClosingFenceExitsFencedCodeBlock() throws {
        let text = "```\n\n```"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return after opening code fence scaffolds editable block")
    func returnAfterOpeningFenceScaffoldsEditableBlock() throws {
        let text = "```swift"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n\n```")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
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

    @Test("Return after the opening fence of an already-closed block does not scaffold a second closer")
    func returnAfterClosedFenceOpenerDoesNotScaffold() {
        // Scaffolding here would split the block: the body falls out and the
        // original closer re-opens an unclosed fence over the rest of the
        // document. A plain (native) newline is the correct edit.
        let text = "```py\ncode\n```\n"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        )
        #expect(result == nil)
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

    @Test("Return on closing code fence keeps native newline behavior")
    func returnOnClosingFenceKeepsNativeNewlineBehavior() {
        let text = "```\ncode\n```"
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Return inside fenced code preserves current line indentation")
    func returnInsideFencedCodePreservesCurrentLineIndentation() throws {
        let text = "```swift\n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return inside CRLF fenced code preserves line ending and indentation")
    func returnInsideCRLFFencedCodePreservesLineEndingAndIndentation() throws {
        let text = "```swift\r\n\tlet value = 1\r\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\r\n\t")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 3, length: 0))
    }

    @Test("Return over selected fenced code text preserves current line indentation")
    func returnOverSelectedFencedCodeTextPreservesCurrentLineIndentation() throws {
        let text = "```swift\n    let value = 1\n```"
        let selection = (text as NSString).range(of: "value")
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        ))

        #expect(result.replacementRange == selection)
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selection.location + 5, length: 0))
    }

    @Test("Return over selection crossing a code fence keeps native replacement")
    func returnOverSelectionCrossingCodeFenceKeepsNativeReplacement() {
        let text = "```swift\n    let value = 1\n```\nAfter"
        let ns = text as NSString
        let selection = NSRange(
            location: ns.range(of: "value").location,
            length: ns.range(of: "After").upperBound - ns.range(of: "value").location
        )
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        )

        #expect(result == nil)
    }

    @Test("Return on an indented blank code line preserves indentation when code follows")
    func returnOnIndentedBlankFencedCodeLinePreservesIndentationWhenCodeFollows() throws {
        let text = "```swift\n    \n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "    \n").location + 4
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return on blank line before closing code fence moves after existing trailing newline")
    func returnOnBlankLineBeforeClosingFenceUsesExistingTrailingNewline() throws {
        let text = "```\n\n```\nnext"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return before longer matching closing code fence exits fenced code block")
    func returnBeforeLongerMatchingClosingFenceExitsFencedCodeBlock() throws {
        let text = "```\n\n````"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Return on blank line before later closing code fence skips blank code lines")
    func returnBeforeLaterClosingFenceSkipsBlankCodeLines() throws {
        let text = "```\n\n\n```"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 9, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 0))
    }

    @Test("Return on blank line inside unclosed code fence inserts closing fence and exits")
    func returnOnBlankLineInsideUnclosedFenceInsertsClosingFenceAndExits() throws {
        let text = "```\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "```\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return on blank line before trailing blank lines in unclosed code fence exits")
    func returnBeforeTrailingBlankLinesInsideUnclosedFenceExits() throws {
        let text = "```\n\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "```\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Return inside display math preserves current line indentation")
    func returnInsideDisplayMathPreservesCurrentLineIndentation() throws {
        let text = "$$\n    x &= y + z\n$$"
        let cursor = (text as NSString).range(of: "y").upperBound
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Return over selected display math text preserves current line indentation")
    func returnOverSelectedDisplayMathTextPreservesCurrentLineIndentation() throws {
        let text = "$$\n    x &= y + z\n$$"
        let selection = (text as NSString).range(of: "y")
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        ))

        #expect(result.replacementRange == selection)
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selection.location + 5, length: 0))
    }

    @Test("Return over selection crossing display math keeps native replacement")
    func returnOverSelectionCrossingDisplayMathKeepsNativeReplacement() {
        let text = "$$\n    x &= y + z\n$$\nAfter"
        let ns = text as NSString
        let selection = NSRange(
            location: ns.range(of: "y").location,
            length: ns.range(of: "After").upperBound - ns.range(of: "y").location
        )
        let result = MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: selection
        )

        #expect(result == nil)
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

    @Test("Inserts Markdown hard line break at insertion point")
    func insertsMarkdownHardLineBreakAtInsertionPoint() throws {
        let text = "First line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "  \n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 8, length: 0))
    }

    @Test("Hard line break preserves local CRLF line ending")
    func hardLineBreakPreservesLocalCRLFLineEnding() throws {
        let text = "First\r\nSecond line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 14, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "  \r\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 18, length: 0))
    }

    @Test("Hard line break replaces selected text")
    func hardLineBreakReplacesSelectedText() throws {
        let text = "First selected line"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 8)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 8))
        #expect(result.replacementString == "  \n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Hard line break on an unindented line inside an open fence inserts a plain newline")
    func hardLineBreakInsideFenceUnindentedLineInsertsPlainNewline() throws {
        // Returning nil here would fall through to NSTextView.insertLineBreak,
        // which writes U+2028 (LINE SEPARATOR) into the Markdown source.
        let text = "```\ncode\n```\n"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Hard line break on an unindented line inside an open math block inserts a plain newline")
    func hardLineBreakInsideMathBlockUnindentedLineInsertsPlainNewline() throws {
        let text = "$$\nx+y\n$$\n"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Hard line break continues unordered list item indentation")
    func hardLineBreakContinuesUnorderedListItemIndentation() throws {
        let text = "- First item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 0))
        #expect(result.replacementString == "  \n  ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 17, length: 0))
    }

    @Test("Hard line break preserves nested list indentation")
    func hardLineBreakPreservesNestedListIndentation() throws {
        let text = "  - Nested item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 15, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "  \n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 22, length: 0))
    }

    @Test("Hard line break continues ordered list item indentation")
    func hardLineBreakContinuesOrderedListItemIndentation() throws {
        let text = "1. First item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 13, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "  \n   ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 19, length: 0))
    }

    @Test("Hard line break continues task list item indentation")
    func hardLineBreakContinuesTaskListItemIndentation() throws {
        let text = "- [ ] Task"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 10, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 10, length: 0))
        #expect(result.replacementString == "  \n      ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 19, length: 0))
    }

    @Test("Hard line break continues blockquote prefix")
    func hardLineBreakContinuesBlockquotePrefix() throws {
        let text = "> Quoted text"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 13, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "  \n> ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 18, length: 0))
    }

    @Test("Hard line break preserves CRLF inside list items")
    func hardLineBreakPreservesCRLFInsideListItems() throws {
        let text = "Intro\r\n- Existing item"
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: 22, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 22, length: 0))
        #expect(result.replacementString == "  \r\n  ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 28, length: 0))
    }

    @Test("Hard line break inside fenced code preserves indentation without Markdown spaces")
    func hardLineBreakInsideFencedCodePreservesIndentationWithoutMarkdownSpaces() throws {
        let text = "```swift\n    let value = 1\n```"
        let cursor = (text as NSString).range(of: "value").upperBound
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Hard line break inside display math preserves indentation without Markdown spaces")
    func hardLineBreakInsideDisplayMathPreservesIndentationWithoutMarkdownSpaces() throws {
        let text = "$$\n    x &= y + z\n$$"
        let cursor = (text as NSString).range(of: "y").upperBound
        let result = try #require(MarkdownBlockEditor.hardLineBreakEdit(
            text: text,
            selectedRange: NSRange(location: cursor, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: cursor, length: 0))
        #expect(result.replacementString == "\n    ")
        #expect(result.selectedRangeAfterEdit == NSRange(location: cursor + 5, length: 0))
    }

    @Test("Backspace at hard line break continuation start removes the hard break")
    func backspaceAtHardLineBreakContinuationStartRemovesHardBreak() throws {
        let text = "First  \nSecond"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 8, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 3))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Backspace at list hard line break continuation removes indentation with the hard break")
    func backspaceAtListHardLineBreakContinuationRemovesIndentationWithHardBreak() throws {
        let text = "- First item  \n  second"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 0))
    }

    @Test("Backspace at empty list hard line break continuation removes indentation with the hard break")
    func backspaceAtEmptyListHardLineBreakContinuationRemovesIndentationWithHardBreak() throws {
        let text = "- First item  \n  "
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 17, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 0))
    }

    @Test("Backspace at blockquote hard line break continuation removes prefix with the hard break")
    func backspaceAtBlockquoteHardLineBreakContinuationRemovesPrefixWithHardBreak() throws {
        let text = "> Quote  \n> next"
        let result = try #require(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Backspace inside hard line break continuation content falls back to native deletion")
    func backspaceInsideHardLineBreakContinuationContentFallsBackToNativeDeletion() {
        let text = "- First item  \n  second"
        let result = MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 18, length: 0)
        )

        #expect(result == nil)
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

    @Test("Return on blank line before closing math block exits display math")
    func returnOnBlankLineBeforeClosingMathBlockExitsDisplayMath() throws {
        let text = "$$\nE = mc^2\n\n$$"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Return on blank line inside unclosed math block inserts closing delimiter and exits")
    func returnOnBlankLineInsideUnclosedMathBlockClosesAndExits() throws {
        let text = "$$\nE = mc^2\n\n"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 13, length: 0))
        #expect(result.replacementString == "$$\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Return exiting math block preserves CRLF line endings")
    func returnExitingMathBlockPreservesCRLFLineEndings() throws {
        let text = "$$\r\nE = mc^2\r\n\r\n$$"
        let result = try #require(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 14, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 18, length: 0))
        #expect(result.replacementString == "\r\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 20, length: 0))
    }

    @Test("Return inside math content does not continue Markdown list syntax")
    func returnInsideMathContentDoesNotContinueMarkdownListSyntax() throws {
        let text = "$$\n- literal math line\n$$"

        #expect(MarkdownBlockEditor.returnEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ) == nil)
    }

    @Test("Command-Return finish moves after closed math block")
    func commandReturnFinishMovesAfterClosedMathBlock() throws {
        let text = "$$\nE = mc^2\n$$\nNext"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 15, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish adds newline after math block at EOF")
    func commandReturnFinishAddsNewlineAfterMathBlockAtEOF() throws {
        let text = "$$\nE = mc^2\n$$"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish adds newline after math block when caret is at EOF")
    func commandReturnFinishAddsNewlineAfterMathBlockWhenCaretIsAtEOF() throws {
        let text = "$$\nE = mc^2\n$$"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 14, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 15, length: 0))
    }

    @Test("Command-Return finish moves after closed code fence")
    func commandReturnFinishMovesAfterClosedCodeFence() throws {
        let text = "```swift\nlet value = 1\n```\nNext"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 27, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish adds newline after code fence at EOF")
    func commandReturnFinishAddsNewlineAfterCodeFenceAtEOF() throws {
        let text = "```swift\nlet value = 1\n```"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 26, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish adds newline after code fence when caret is at EOF")
    func commandReturnFinishAddsNewlineAfterCodeFenceWhenCaretIsAtEOF() throws {
        let text = "```swift\nlet value = 1\n```"
        let result = try #require(MarkdownBlockEditor.finishBlockEdit(
            text: text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 26, length: 0))
        #expect(result.replacementString == "\n")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 27, length: 0))
    }

    @Test("Command-Return finish ignores ordinary paragraphs")
    func commandReturnFinishIgnoresOrdinaryParagraphs() {
        #expect(MarkdownBlockEditor.finishBlockEdit(
            text: "Paragraph\nNext",
            selectedRange: NSRange(location: 3, length: 0)
        ) == nil)
    }

    @Test("Command-Return finish leaves code content line endings to Return handling")
    func commandReturnFinishIgnoresCodeContentLineEnd() {
        #expect(MarkdownBlockEditor.finishBlockEdit(
            text: "```swift\nlet value = 1\n```\nNext",
            selectedRange: NSRange(location: 22, length: 0)
        ) == nil)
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
