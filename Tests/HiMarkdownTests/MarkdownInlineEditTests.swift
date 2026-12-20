import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown inline editing")
struct MarkdownInlineEditTests {
    @Test("Wraps selected text as strong emphasis")
    func wrapsStrongSelection() throws {
        let text = "Make this bold"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 10, length: 4),
            style: .strong
        ))

        #expect(result.replacementRange == NSRange(location: 10, length: 4))
        #expect(result.replacementString == "**bold**")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 12, length: 4))
    }

    @Test("Toggling off removes delimiters when the selection includes them")
    func togglesOffWhenSelectionSpansDelimiters() throws {
        // Selecting the whole `**word**` and toggling bold un-bolds it rather
        // than double-wrapping to `****word****`.
        let text = "a **word** b"
        let range = (text as NSString).range(of: "**word**")
        let result = try #require(MarkdownInlineEditor.edit(text: text, selectedRange: range, style: .strong))
        #expect((text as NSString)
            .replacingCharacters(in: result.replacementRange, with: result.replacementString) == "a word b")
    }

    @Test("Toggling emphasis with the caret just past a closing delimiter does not merge adjacent spans")
    func doesNotMergeAdjacentSpansWhenCaretAfterClosingDelimiter() {
        // Caret at location 5 sits immediately after the first `*one*` closing
        // `*`. Toggling must not pair that closing delimiter with the next
        // span's opening delimiter (which would delete both → `*one two*`).
        let text = "*one* *two*"
        let edit = MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            style: .emphasis
        )
        let result = edit.map { (text as NSString).replacingCharacters(
            in: $0.replacementRange,
            with: $0.replacementString
        ) } ?? text
        #expect(result != "*one two*")
        #expect(result.contains("*one*"))
        #expect(result.contains("*two*"))
    }

    @Test("Wrapping a selection that ends in a newline keeps the newline outside the delimiters")
    func keepsTrailingNewlineOutsideDelimiters() throws {
        // `**word\n**` would render the delimiters literally; the newline must be
        // hoisted out so the emphasis is valid.
        let result = try #require(MarkdownInlineEditor.edit(
            text: "word\nx",
            selectedRange: NSRange(location: 0, length: 5),
            style: .strong
        ))
        #expect(result.replacementString == "**word**\n")
    }

    @Test("Emphasizing a whitespace-only selection inserts an empty pair, not literal delimiters")
    func whitespaceOnlySelectionInsertsEmptyPair() throws {
        // `a**   **b` renders the asterisks literally; there is no content to
        // emphasize, so insert an empty pair with the caret between it.
        let result = try #require(MarkdownInlineEditor.edit(
            text: "a   b",
            selectedRange: NSRange(location: 1, length: 3),
            style: .strong
        ))
        let applied = ("a   b" as NSString).replacingCharacters(
            in: result.replacementRange,
            with: result.replacementString
        )
        #expect(applied == "a****   b")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Toggling emphasis off with the caret inside a span removes its delimiters")
    func togglesOffFromCaretInsideSpan() throws {
        let text = "*one* *two*"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0),
            style: .emphasis
        ))
        let applied = (text as NSString).replacingCharacters(
            in: result.replacementRange,
            with: result.replacementString
        )
        #expect(applied == "one *two*")
    }

    @Test("Toggling emphasis off does not pair an escaped asterisk as the closing delimiter")
    func togglesOffSkippingEscapedClosingDelimiter() throws {
        // `*a\*b*` is emphasis whose content contains a literal (escaped) `*`.
        // Removing emphasis must strip the real outer `*` pair (0 and 5), not
        // match the escaped `\*` at index 3 as the close — which corrupted the
        // text to "a\b*".
        let text = "*a\\*b*"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0),
            style: .emphasis
        ))
        let applied = (text as NSString).replacingCharacters(
            in: result.replacementRange,
            with: result.replacementString
        )
        #expect(applied == "a\\*b")
    }

    @Test("Toggling emphasis off around a selection ignores an escaped trailing delimiter")
    func togglesOffAroundSelectionSkippingEscapedClosing() {
        // Selection "b" inside `*a\*b*`: the candidate closing just past the
        // selection must be the real `*` at the end, not the escaped one.
        let text = "*a\\*b*"
        let edit = MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 4, length: 1),
            style: .emphasis
        )
        let applied = edit.map { (text as NSString).replacingCharacters(
            in: $0.replacementRange,
            with: $0.replacementString
        ) } ?? text
        // Whatever it does, it must never strip or split on the escaped `\*`.
        #expect(!applied.contains("a\\b"))
    }

    @Test("Toggling a selection whose opening delimiter is escaped must not strip it")
    func doesNotUnwrapSelectionWithEscapedOpeningDelimiter() {
        // In `a\*b*c` the `*` at index 2 is escaped (a literal asterisk), so
        // `*b*` is not real emphasis. Toggling the selected `*b*` must not strip
        // those characters down to `b` (which corrupted the source to `a\bc`).
        let text = "a\\*b*c"
        let edit = MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 2, length: 3),
            style: .emphasis
        )
        let applied = edit.map { (text as NSString).replacingCharacters(
            in: $0.replacementRange,
            with: $0.replacementString
        ) } ?? text
        #expect(applied != "a\\bc")
    }

    @Test("Skipping an escaped closing delimiter also holds for underscore emphasis")
    func togglesOffSkippingEscapedUnderscoreClose() throws {
        // The escape-aware closing scan must work for every single-character
        // emphasis delimiter, not just `*`. `_a\_b_` carries a literal `\_`.
        let text = "_a\\_b_"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 2, length: 0),
            style: .emphasis
        ))
        let applied = (text as NSString).replacingCharacters(
            in: result.replacementRange,
            with: result.replacementString
        )
        #expect(applied == "a\\_b")
    }

    @Test("Wraps selected text as emphasis")
    func wrapsEmphasisSelection() throws {
        let text = "Make this italic"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 10, length: 6),
            style: .emphasis
        ))

        #expect(result.replacementRange == NSRange(location: 10, length: 6))
        #expect(result.replacementString == "*italic*")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 11, length: 6))
    }

    @Test("Inserts empty strong delimiter pair at insertion point")
    func insertsStrongPairAtInsertionPoint() throws {
        let text = "Make bold"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            style: .strong
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "****")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Typing asterisk inserts paired delimiter")
    func typingAsteriskInsertsPairedDelimiter() throws {
        let text = "Make bold"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "*"
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "**")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Typing backtick inserts paired delimiter")
    func typingBacktickInsertsPairedDelimiter() throws {
        let text = "Use code"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0),
            delimiter: "`"
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 0))
        #expect(result.replacementString == "``")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Typing single quote inserts paired quotes")
    func typingSingleQuoteInsertsPairedQuotes() throws {
        let text = "Say "
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0),
            delimiter: "'"
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 0))
        #expect(result.replacementString == "''")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Typing underscore inserts paired delimiter")
    func typingUnderscoreInsertsPairedDelimiter() throws {
        let text = "Make "
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "_"
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "__")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Typing underscore inside word keeps native insertion")
    func typingUnderscoreInsideWordKeepsNativeInsertion() {
        let text = "snakecase"
        let result = MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "_"
        )

        #expect(result == nil)
    }

    @Test("Typing opening bracket inserts paired bracket")
    func typingOpeningBracketInsertsPairedBracket() throws {
        let text = "Read docs"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "["
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "[]")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Typing opening parenthesis inserts paired parenthesis")
    func typingOpeningParenthesisInsertsPairedParenthesis() throws {
        let text = "Read []"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0),
            delimiter: "("
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 0))
        #expect(result.replacementString == "()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 8, length: 0))
    }

    @Test("Typing opening bracket before an existing bracket inserts a pair, not a skip")
    func typingOpeningBracketBeforeIdenticalBracketInsertsPair() throws {
        // `[` is asymmetric — typing it before an existing `[` must insert `[]`,
        // never glide past the existing bracket and drop the keystroke.
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: "[x]",
            selectedRange: NSRange(location: 0, length: 0),
            delimiter: "["
        ))
        #expect(result.replacementString == "[]")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 1, length: 0))
    }

    @Test("Typing opening parenthesis before an existing parenthesis inserts a pair")
    func typingOpeningParenBeforeIdenticalParenInsertsPair() throws {
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: "(y)",
            selectedRange: NSRange(location: 0, length: 0),
            delimiter: "("
        ))
        #expect(result.replacementString == "()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 1, length: 0))
    }

    @Test("Typing delimiter over selected text wraps selection")
    func typingDelimiterOverSelectedTextWrapsSelection() throws {
        let text = "Make bold"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 4),
            delimiter: "*"
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "*bold*")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 4))
    }

    @Test("Typing bracket over selected text wraps selection")
    func typingBracketOverSelectedTextWrapsSelection() throws {
        let text = "Read docs"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 4),
            delimiter: "["
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "[docs]")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 4))
    }

    @Test("Typing double quote over selected text wraps selection")
    func typingDoubleQuoteOverSelectedTextWrapsSelection() throws {
        let text = "Say hello"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 5),
            delimiter: "\""
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 5))
        #expect(result.replacementString == "\"hello\"")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 5))
    }

    @Test("Typing single quote over selected text wraps selection")
    func typingSingleQuoteOverSelectedTextWrapsSelection() throws {
        let text = "Say hello"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 5),
            delimiter: "'"
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 5))
        #expect(result.replacementString == "'hello'")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 5))
    }

    @Test("Typing closing delimiter skips over existing delimiter")
    func typingClosingDelimiterSkipsOverExistingDelimiter() throws {
        let text = "Make ** bold"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0),
            delimiter: "*"
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Typing closing bracket skips over existing bracket")
    func typingClosingBracketSkipsOverExistingBracket() throws {
        let text = "Read []"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0),
            delimiter: "]"
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Typing closing double quote skips over existing quote")
    func typingClosingDoubleQuoteSkipsOverExistingQuote() throws {
        let text = "Say \"\""
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "\""
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Typing closing single quote skips over existing quote")
    func typingClosingSingleQuoteSkipsOverExistingQuote() throws {
        let text = "Say ''"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "'"
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Typing single quote inside word keeps native insertion")
    func typingSingleQuoteInsideWordKeepsNativeInsertion() {
        let text = "dont"
        let result = MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 3, length: 0),
            delimiter: "'"
        )

        #expect(result == nil)
    }

    @Test("Typing closing parenthesis without existing parenthesis keeps native insertion")
    func typingClosingParenthesisWithoutExistingParenthesisKeepsNativeInsertion() {
        let text = "Read [docs]("
        let result = MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0),
            delimiter: ")"
        )

        #expect(result == nil)
    }

    @Test("Typing closing parenthesis skips over existing parenthesis")
    func typingClosingParenthesisSkipsOverExistingParenthesis() throws {
        let text = "Read [docs]()"
        let result = try #require(MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0),
            delimiter: ")"
        ))

        #expect(result.replacementRange == NSRange(location: 12, length: 0))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 13, length: 0))
    }

    @Test("Typing delimiter over multiline selection keeps native replacement")
    func typingDelimiterOverMultilineSelectionKeepsNativeReplacement() {
        let text = "one\ntwo"
        let result = MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 0, length: 7),
            delimiter: "*"
        )

        #expect(result == nil)
    }

    @Test("Typing unsupported delimiter keeps native insertion")
    func typingUnsupportedDelimiterKeepsNativeInsertion() {
        let text = "Make bold"
        let result = MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            delimiter: "~"
        )

        #expect(result == nil)
    }

    @Test("Deletes empty strong delimiter pair as one edit")
    func deletesEmptyStrongDelimiterPairAsOneEdit() throws {
        let text = "Make ****bold"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Forward deletes empty strong delimiter pair as one edit")
    func forwardDeletesEmptyStrongDelimiterPairAsOneEdit() throws {
        let text = "Make ****bold"
        let result = try #require(MarkdownInlineEditor.emptyPairForwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes empty bracket pair as one edit")
    func deletesEmptyBracketPairAsOneEdit() throws {
        let text = "Read []docs"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Forward deletes empty bracket pair as one edit")
    func forwardDeletesEmptyBracketPairAsOneEdit() throws {
        let text = "Read []docs"
        let result = try #require(MarkdownInlineEditor.emptyPairForwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes empty parenthesis pair as one edit")
    func deletesEmptyParenthesisPairAsOneEdit() throws {
        let text = "Read [docs]()"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 12, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 11, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 11, length: 0))
    }

    @Test("Does not delete non-empty bracket pair")
    func doesNotDeleteNonEmptyBracketPair() {
        let text = "Read [docs]"
        let result = MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Inserts empty emphasis delimiter pair at insertion point")
    func insertsEmphasisPairAtInsertionPoint() throws {
        let text = "Make italic"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0),
            style: .emphasis
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "**")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Deletes empty emphasis delimiter pair as one edit")
    func deletesEmptyEmphasisDelimiterPairAsOneEdit() throws {
        let text = "Make **italic"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes empty underscore emphasis pair as one edit")
    func deletesEmptyUnderscoreEmphasisPairAsOneEdit() throws {
        let text = "Make __italic"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Forward deletes empty underscore emphasis pair as one edit")
    func forwardDeletesEmptyUnderscoreEmphasisPairAsOneEdit() throws {
        let text = "Make __italic"
        let result = try #require(MarkdownInlineEditor.emptyPairForwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes empty underscore strong pair as one edit")
    func deletesEmptyUnderscoreStrongPairAsOneEdit() throws {
        let text = "Make ____strong"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Wraps selected text as inline code")
    func wrapsInlineCodeSelection() throws {
        let text = "Use print here"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 4, length: 5),
            style: .code
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 5))
        #expect(result.replacementString == "`print`")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 5))
    }

    @Test("Wraps selected text as inline math")
    func wrapsInlineMathSelection() throws {
        let text = "set x = ab here"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 8, length: 2),
            style: .inlineMath
        ))

        #expect(result.replacementRange == NSRange(location: 8, length: 2))
        #expect(result.replacementString == "$ab$")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 2))
    }

    @Test("Inserts inline math delimiters with empty selection")
    func insertsInlineMathDelimitersAtCursor() throws {
        let text = "ab"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 1, length: 0),
            style: .inlineMath
        ))

        #expect(result.replacementString == "$$")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 2, length: 0))
    }

    @Test("Toggles inline math off around selected text")
    func togglesInlineMathOffAroundSelection() throws {
        let text = "x = $ab$ here"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 2),
            style: .inlineMath
        ))

        // The wrap delimiters around "ab" are stripped, removing the math markup.
        #expect(result.replacementString == "ab")
    }

    @Test("Wraps selected text in wikilink brackets")
    func wrapsWikilinkSelection() throws {
        let text = "see Topic here"
        let result = try #require(MarkdownInlineEditor.wikilinkEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 5)
        ))

        #expect(result.replacementString == "[[Topic]]")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 5))
    }

    @Test("Inserts empty wikilink brackets at caret")
    func insertsEmptyWikilinkAtCursor() throws {
        let text = "ab"
        let result = try #require(MarkdownInlineEditor.wikilinkEdit(
            text: text,
            selectedRange: NSRange(location: 1, length: 0)
        ))

        #expect(result.replacementString == "[[]]")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 3, length: 0))
    }

    @Test("Toggles wikilink off when selection wraps `[[X]]`")
    func togglesWikilinkOffWhenSelectionWrapsBrackets() throws {
        let text = "see [[Topic]] here"
        let result = try #require(MarkdownInlineEditor.wikilinkEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 9)
        ))

        #expect(result.replacementString == "Topic")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 5))
    }

    @Test("Toggles wikilink off when selection sits inside `[[ … ]]`")
    func togglesWikilinkOffWhenSelectionInsideBrackets() throws {
        let text = "see [[Topic]] here"
        let result = try #require(MarkdownInlineEditor.wikilinkEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 5)
        ))

        #expect(result.replacementString == "Topic")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 5))
    }

    @Test("Wraps selected text in highlight markers")
    func wrapsHighlightSelection() throws {
        let text = "Mark important text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 9),
            style: .highlight
        ))

        #expect(result.replacementString == "==important==")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 9))
    }

    @Test("Toggles highlight off when selection includes the delimiters")
    func togglesHighlightOff() throws {
        let text = "Mark ==important== text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 13),
            style: .highlight
        ))

        #expect(result.replacementString == "important")
    }

    @Test("Wraps selected text in an HTML comment")
    func wrapsHTMLCommentSelection() throws {
        let text = "Hide this draft"
        let result = try #require(MarkdownInlineEditor.htmlCommentEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 4)
        ))

        #expect(result.replacementString == "<!-- this -->")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 10, length: 4))
    }

    @Test("Inserts empty HTML comment at caret")
    func insertsEmptyHTMLCommentAtCursor() throws {
        let text = "ab"
        let result = try #require(MarkdownInlineEditor.htmlCommentEdit(
            text: text,
            selectedRange: NSRange(location: 1, length: 0)
        ))

        #expect(result.replacementString == "<!--  -->")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Toggles HTML comment off when selection spans `<!-- X -->`")
    func togglesHTMLCommentOffWhenSelectionWrapsMarkers() throws {
        let text = "x <!-- hidden --> y"
        let result = try #require(MarkdownInlineEditor.htmlCommentEdit(
            text: text,
            selectedRange: NSRange(location: 2, length: 15)
        ))

        #expect(result.replacementString == "hidden")
    }

    @Test("Wraps selected text as strikethrough")
    func wrapsStrikethroughSelection() throws {
        let text = "Mark deleted text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 7),
            style: .strikethrough
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 7))
        #expect(result.replacementString == "~~deleted~~")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 7))
    }

    @Test("Inserts empty inline code delimiter pair at insertion point")
    func insertsInlineCodePairAtInsertionPoint() throws {
        let text = "Use code"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0),
            style: .code
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 0))
        #expect(result.replacementString == "``")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Deletes empty inline code delimiter pair as one edit")
    func deletesEmptyInlineCodeDelimiterPairAsOneEdit() throws {
        let text = "Use ``code"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 2))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 0))
    }

    @Test("Deletes empty strikethrough delimiter pair as one edit")
    func deletesEmptyStrikethroughDelimiterPairAsOneEdit() throws {
        let text = "Mark ~~~~deleted"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Does not delete non-empty delimiter pair")
    func doesNotDeleteNonEmptyDelimiterPair() {
        let text = "Make **bold** text"
        let result = MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Wraps selected text as link and selects empty destination")
    func wrapsSelectedTextAsLink() throws {
        let text = "Visit example"
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 7))
        #expect(result.replacementString == "[example]()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Inserts empty link at insertion point and selects title position")
    func insertsEmptyLinkAtInsertionPoint() throws {
        let text = "Visit"
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 0))
        #expect(result.replacementString == "[]()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Deletes empty link scaffold as one edit")
    func deletesEmptyLinkScaffoldAsOneEdit() throws {
        let text = "Visit []()now"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Forward deletes empty link scaffold as one edit")
    func forwardDeletesEmptyLinkScaffoldAsOneEdit() throws {
        let text = "Visit []()now"
        let result = try #require(MarkdownInlineEditor.emptyPairForwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 4))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Deletes empty image scaffold as one edit")
    func deletesEmptyImageScaffoldAsOneEdit() throws {
        let text = "Show ![]()now"
        let result = try #require(MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Forward deletes empty image scaffold as one edit")
    func forwardDeletesEmptyImageScaffoldAsOneEdit() throws {
        let text = "Show ![]()now"
        let result = try #require(MarkdownInlineEditor.emptyPairForwardDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 5))
        #expect(result.replacementString == "")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 0))
    }

    @Test("Does not delete non-empty link scaffold")
    func doesNotDeleteNonEmptyLinkScaffold() {
        let text = "Visit [example]()now"
        let result = MarkdownInlineEditor.emptyPairDeletionEdit(
            text: text,
            selectedRange: NSRange(location: 10, length: 0)
        )

        #expect(result == nil)
    }

    @Test("Wraps selected text with pasted link destination")
    func wrapsSelectedTextWithPastedLinkDestination() throws {
        let text = "Read docs today"
        let selectedRange = (text as NSString).range(of: "docs")
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: selectedRange,
            destination: "https://example.com/docs"
        ))

        #expect(result.replacementRange == selectedRange)
        #expect(result.replacementString == "[docs](https://example.com/docs)")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 37, length: 0))
    }

    @Test("Rejects pasted link destination without selected text")
    func rejectsPastedLinkDestinationWithoutSelectedText() {
        let result = MarkdownInlineEditor.linkEdit(
            text: "Read docs today",
            selectedRange: NSRange(location: 5, length: 0),
            destination: "https://example.com/docs"
        )

        #expect(result == nil)
    }

    @Test("Uses angle bracket destination for pasted URL containing parentheses")
    func usesAngleBracketDestinationForPastedURLContainingParentheses() throws {
        let text = "Read API today"
        let selectedRange = (text as NSString).range(of: "API")
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: selectedRange,
            destination: "https://example.com/function(arg)"
        ))

        #expect(result.replacementString == "[API](<https://example.com/function(arg)>)")
    }

    @Test("Uses angle bracket destination for a URL with a lone unbalanced paren")
    func usesAngleBracketDestinationForUnbalancedParenURL() throws {
        // A lone `(` (no matching `)`) must still force the angle form, or the
        // parser's paren balancing rejects the resulting link on re-parse.
        let text = "Read API today"
        let selectedRange = (text as NSString).range(of: "API")
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: selectedRange,
            destination: "https://example.com/a(b"
        ))

        #expect(result.replacementString == "[API](<https://example.com/a(b>)")
    }

    @Test("Wraps selected text as image alt text and selects empty destination")
    func wrapsSelectedTextAsImage() throws {
        let text = "Show diagram"
        let result = try #require(MarkdownInlineEditor.imageEdit(
            text: text,
            selectedRange: NSRange(location: 5, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 7))
        #expect(result.replacementString == "![diagram]()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 16, length: 0))
    }

    @Test("Inserts empty image at insertion point and selects alt text position")
    func insertsEmptyImageAtInsertionPoint() throws {
        let text = "Show"
        let result = try #require(MarkdownInlineEditor.imageEdit(
            text: text,
            selectedRange: NSRange(location: 4, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 0))
        #expect(result.replacementString == "![]()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Rejects ranges outside the source text")
    func rejectsInvalidRange() {
        let result = MarkdownInlineEditor.edit(
            text: "short",
            selectedRange: NSRange(location: 40, length: 1),
            style: .strong
        )

        #expect(result == nil)
    }

    @Test("Removes strong delimiters around a selected strong span")
    func removesStrongDelimitersAroundSelection() throws {
        let text = "Make **bold** text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 7, length: 4),
            style: .strong
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 8))
        #expect(result.replacementString == "bold")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 4))
    }

    @Test("Does not remove escaped strong-like delimiters around selected text")
    func doesNotRemoveEscapedStrongLikeDelimitersAroundSelection() throws {
        let text = #"Make \**bold** text"#
        let selectedRange = (text as NSString).range(of: "bold")
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: selectedRange,
            style: .strong
        ))

        #expect(result.replacementRange == selectedRange)
        #expect(result.replacementString == "**bold**")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selectedRange.location + 2, length: 4))
    }

    @Test("Removes emphasis delimiters around a selected emphasis span")
    func removesEmphasisDelimitersAroundSelection() throws {
        let text = "Make *italic* text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 6, length: 6),
            style: .emphasis
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 8))
        #expect(result.replacementString == "italic")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 6))
    }

    @Test("Removes underscore emphasis delimiters around a selected emphasis span")
    func removesUnderscoreEmphasisDelimitersAroundSelection() throws {
        let text = "Make _italic_ text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 6, length: 6),
            style: .emphasis
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 8))
        #expect(result.replacementString == "italic")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 6))
    }

    @Test("Removes strong delimiters when insertion point is inside a strong span")
    func removesStrongDelimitersAtInsertionPointInsideSpan() throws {
        let text = "Make **bold** text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0),
            style: .strong
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 8))
        #expect(result.replacementString == "bold")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Removes underscore strong delimiters when insertion point is inside a strong span")
    func removesUnderscoreStrongDelimitersAtInsertionPointInsideSpan() throws {
        let text = "Make __bold__ text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 9, length: 0),
            style: .strong
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 8))
        #expect(result.replacementString == "bold")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 7, length: 0))
    }

    @Test("Removes inline code delimiters around a selected code span")
    func removesInlineCodeDelimitersAroundSelection() throws {
        let text = "Use `print` here"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 5, length: 5),
            style: .code
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 7))
        #expect(result.replacementString == "print")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 4, length: 5))
    }

    @Test("Removes strikethrough delimiters around a selected strikethrough span")
    func removesStrikethroughDelimitersAroundSelection() throws {
        let text = "Mark ~~deleted~~ text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 7, length: 7),
            style: .strikethrough
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 11))
        #expect(result.replacementString == "deleted")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 7))
    }

    @Test("Removes inline code delimiters when insertion point is inside a code span")
    func removesInlineCodeDelimitersAtInsertionPointInsideSpan() throws {
        let text = "Use `print` here"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 7, length: 0),
            style: .code
        ))

        #expect(result.replacementRange == NSRange(location: 4, length: 7))
        #expect(result.replacementString == "print")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 0))
    }

    @Test("Does not remove only the inner backticks from a double-backtick code span")
    func doesNotUnbalanceDoubleBacktickCodeAroundSelection() throws {
        let text = "Use ``code`` here"
        let selectedRange = (text as NSString).range(of: "code")
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: selectedRange,
            style: .code
        ))

        #expect(result.replacementRange != NSRange(location: 5, length: 6))
        #expect(result.replacementString != "code")
    }

    @Test("Removes link markup around selected link text")
    func removesLinkMarkupAroundSelectedText() throws {
        let text = "Visit [example](https://example.com) now"
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 30))
        #expect(result.replacementString == "example")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 6, length: 7))
    }

    @Test("Does not remove escaped link-like markup around selected text")
    func doesNotRemoveEscapedLinkLikeMarkupAroundSelection() throws {
        let text = #"Visit \[example](https://example.com) now"#
        let selectedRange = (text as NSString).range(of: "example")
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: selectedRange
        ))

        #expect(result.replacementRange == selectedRange)
        #expect(result.replacementString == "[example]()")
        #expect(result.selectedRangeAfterEdit == NSRange(location: selectedRange.location + 10, length: 0))
    }

    @Test("Removes link markup when destination contains balanced parentheses")
    func removesLinkMarkupWithBalancedParenthesesDestination() throws {
        let text = "Read [API](https://example.com/function(arg)) now"
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: NSRange(location: 6, length: 3)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 40))
        #expect(result.replacementString == "API")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 3))
    }

    @Test("Removes link markup when insertion point is inside link text")
    func removesLinkMarkupAtInsertionPointInsideLinkText() throws {
        let text = "Visit [example](https://example.com) now"
        let result = try #require(MarkdownInlineEditor.linkEdit(
            text: text,
            selectedRange: NSRange(location: 10, length: 0)
        ))

        #expect(result.replacementRange == NSRange(location: 6, length: 30))
        #expect(result.replacementString == "example")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 9, length: 0))
    }

    @Test("Removes image markup around selected alt text")
    func removesImageMarkupAroundSelectedAltText() throws {
        let text = "Show ![diagram](images/diagram.png) now"
        let result = try #require(MarkdownInlineEditor.imageEdit(
            text: text,
            selectedRange: NSRange(location: 7, length: 7)
        ))

        #expect(result.replacementRange == NSRange(location: 5, length: 30))
        #expect(result.replacementString == "diagram")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 5, length: 7))
    }

    @Test("Applying emphasis inside a strong span does not treat strong delimiters as emphasis")
    func emphasisDoesNotUnwrapHalfOfStrongDelimiters() throws {
        let text = "Make **bold** text"
        let result = try #require(MarkdownInlineEditor.edit(
            text: text,
            selectedRange: NSRange(location: 7, length: 4),
            style: .emphasis
        ))

        #expect(result.replacementRange == NSRange(location: 7, length: 4))
        #expect(result.replacementString == "*bold*")
        #expect(result.selectedRangeAfterEdit == NSRange(location: 8, length: 4))
    }
}

/// Multi-line selections wrap per line: one cross-block wrap broke the
/// first line's marker (`**- a\n- b**`) and the span could not render
/// across the block boundary anyway.
@Suite struct MarkdownMultiLineWrapTests {
    private func applied(_ text: String, range: NSRange, style: MarkdownInlineStyle) -> String? {
        guard let result = MarkdownInlineEditor.multiLineWrapReplacements(
            text: text, selectedRange: range, style: style
        ) else { return nil }
        let mutable = NSMutableString(string: text)
        for replacement in result.replacements.sorted(by: { $0.range.location > $1.range.location }) {
            mutable.replaceCharacters(in: replacement.range, with: replacement.replacement)
        }
        return mutable as String
    }

    @Test func boldAcrossListItemsWrapsEachContent() {
        let text = "- a\n- b\n"
        let result = applied(text, range: NSRange(location: 0, length: (text as NSString).length), style: .strong)
        #expect(result == "- **a**\n- **b**\n")
    }

    @Test func blankLinesAreSkipped() {
        let text = "first\n\nsecond\n"
        let result = applied(text, range: NSRange(location: 0, length: (text as NSString).length), style: .strong)
        #expect(result == "**first**\n\n**second**\n")
    }

    @Test func fullyWrappedLinesUnwrap() {
        let text = "- **a**\n- **b**\n"
        let result = applied(text, range: NSRange(location: 0, length: (text as NSString).length), style: .strong)
        #expect(result == "- a\n- b\n")
    }

    @Test func singleLineSelectionFallsThrough() {
        #expect(applied("plain text\n", range: NSRange(location: 0, length: 5), style: .strong) == nil)
    }
}
