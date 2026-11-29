import AppKit

extension MarkdownTextViewContainer {
    func handleTabCommand(isBackward: Bool) -> Bool {
        applyTableTabNavigation(isBackward: isBackward)
            || applyIndentationEdit(isBackward ? .outdent : .indent)
    }

    func handleReturnCommand(selectedRange: NSRange) -> Bool {
        applyReturnEdit(in: selectedRange)
            || applyParagraphBreakReturnEdit(in: selectedRange)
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
              !textView.hasMarkedText(),
              selectionSpansMultipleLines else {
            return false
        }

        return applyCodeBlockIndentEdit(.indent)
    }

    func handleDirectBacktabCommand() -> Bool {
        guard !isApplyingStructuredEdit, !textView.hasMarkedText() else {
            return false
        }

        return applyIndentationEdit(.outdent)
            || applyCodeBlockIndentEdit(.outdent)
    }
}
