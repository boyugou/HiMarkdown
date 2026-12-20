import AppKit

extension MarkdownTextViewContainer {
    func handleTabCommand(isBackward: Bool) -> Bool {
        applyTableTabNavigation(isBackward: isBackward)
            || (!isBackward && applyEmphasisPairWhitespaceEdit(
                "\t",
                replacementRange: NSRange(location: NSNotFound, length: 0)
            ))
            || (!isBackward && commitOrderedListMarkerWithTab())
            || applyIndentationEdit(isBackward ? .outdent : .indent)
            || caretIsOnListWithoutIndentTarget()
    }

    private func commitOrderedListMarkerWithTab() -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0,
              let marker = orderedListMarker(endingAt: selection.location, in: sourceTextStorage.string as NSString),
              !marker.hasSeparatingWhitespace else { return false }
        textView.insertText("\t", replacementRange: selection)
        return true
    }

    private func caretIsOnListWithoutIndentTarget() -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(),
              !caretIsInLiteralTypingContext(selection.location) else { return false }
        return MarkdownBlockEditor.isListIndentationPosition(in: textView.string, selectedRange: selection)
    }

    func handleReturnCommand(selectedRange: NSRange) -> Bool {
        applyTableOfContentsReturnEdit(in: selectedRange)
            || applySetextHeadingReturnEdit(in: selectedRange)
            || applyReturnEdit(in: selectedRange)
            || applyParagraphBreakReturnEdit(in: selectedRange)
            || applySingleReturnOverPendingEmphasisPair(in: selectedRange)
    }

    func handleCommandReturnCommand(selectedRange: NSRange?) -> Bool {
        guard let selectedRange else {
            return applyTableNewRowEdit()
        }

        return applyTableNewRowEdit()
            || applyReturnEdit(in: selectedRange)
            || applyFinishBlockEdit(in: selectedRange)
    }

    func handleDirectReturnCommand(selectedRange: NSRange) -> Bool {
        guard !isApplyingStructuredEdit, !textView.hasMarkedText() else {
            return false
        }

        return handleReturnCommand(selectedRange: selectedRange)
    }

    func handleDirectCommandReturnCommand(selectedRange: NSRange) -> Bool {
        guard !isApplyingStructuredEdit, !textView.hasMarkedText() else {
            return false
        }

        return handleCommandReturnCommand(selectedRange: selectedRange)
    }

    func handleDirectTabCommand(selectionSpansMultipleLines: Bool) -> Bool {
        guard !isApplyingStructuredEdit,
              !textView.hasMarkedText() else {
            return false
        }

        return handleTabCommand(isBackward: false)
            || (selectionSpansMultipleLines && applyCodeBlockIndentEdit(.indent))
    }

    func handleDirectBacktabCommand() -> Bool {
        guard !isApplyingStructuredEdit, !textView.hasMarkedText() else {
            return false
        }

        return handleTabCommand(isBackward: true)
            || applyCodeBlockIndentEdit(.outdent)
    }
}
