import AppKit

extension MarkdownTextViewContainer {
    /// Backspace at a blockquote or ATX heading content start: removes the
    /// marker as a unit (a nested quote outdents one level per press). The
    /// markers are frozen-concealed, so a per-character delete there would
    /// remove an invisible character with no visual feedback (`> quote` to
    /// `>quote` looks unchanged; `# Head` collapses to a literal `#Head`).
    func applyQuoteOrHeadingMarkerBackspaceEdit() -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ), !currentParsedDocument(source: textView.string).overlapsLiteralSource(edit.replacementRange) else {
            return false
        }

        apply(edit)
        return true
    }

    func applyPendingEmphasisBackspace() -> Bool {
        guard let selectedRange = singleSelectedRange(),
              let plan = pendingEmphasisPair?.backspacePlan(in: textView.string, selection: selectedRange)
        else { return false }
        applyDelimiterTypingPlan(plan)
        return true
    }

    func applyEmptyMarkupPairDeletionEdit() -> Bool {
        if applyPendingEmphasisBackspace() { return true }
        guard let selectedRange = singleSelectedRange(),
              // Inside code, adjacent delimiters are literal content: typing
              // never auto-pairs there, so backspace deletes one character,
              // not the "pair".
              !caretIsInCodeContext(selectedRange.location),
              let edit = MarkdownInlineEditor.emptyPairDeletionEdit(
                  text: textView.string,
                  selectedRange: selectedRange,
                  protectedSpans: emptyPairProtectedSpans
              ) else {
            return false
        }

        apply(edit)
        return true
    }

    func applyEmptyMarkupPairForwardDeletionEdit() -> Bool {
        guard let selectedRange = singleSelectedRange(),
              !caretIsInCodeContext(selectedRange.location),
              let edit = MarkdownInlineEditor.emptyPairForwardDeletionEdit(
                  text: textView.string,
                  selectedRange: selectedRange,
                  protectedSpans: emptyPairProtectedSpans
              ) else {
            return false
        }

        apply(edit)
        return true
    }

    private func emptyPairProtectedSpans() -> [MarkdownSpan] {
        let source = textView.string
        let document = currentParsedDocument(source: source)
        let nested: [MarkdownSpan]
        if lastRenderedTextVersion == textVersion, let cached = lastRenderedNestedEmphasisSpans {
            nested = cached
        } else {
            nested = MarkdownParser(syntaxOptions: syntaxOptions).nestedEmphasisSpans(source, blocks: document.blocks)
        }
        return document.spans + nested
    }
}
