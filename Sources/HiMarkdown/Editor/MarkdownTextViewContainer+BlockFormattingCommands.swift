import AppKit

extension MarkdownTextViewContainer {
    func applyCodeBlockEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.fencedCodeEdit(
                text: textView.string,
                selectedRange: selectedRange,
                defaultLanguage: UserDefaults.standard.string(forKey: EditorPreferences.defaultCodeBlockLanguageKey) ?? EditorPreferences.defaultCodeBlockLanguage
              ) else {
            return
        }

        apply(edit, actionName: "Code Block")
    }

    func applyMathBlockEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.mathBlockEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        apply(edit, actionName: "Math Block")
    }

    func applyThematicBreakEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.thematicBreakEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        apply(edit, actionName: "Thematic Break")
    }

    func applyBlockquoteEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.blockquoteEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        apply(edit, actionName: "Blockquote")
    }

    func applyUnorderedListEdit() {
        guard isActiveEditor,
              singleSelectedRange().map({ !locationIsInLeadingFrontMatter($0.location) }) ?? false,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.unorderedListEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        // Toggling can split or join ordered runs; renumber so the literal
        // markers stay sequential, as one undo step with the toggle.
        withOrderedListRenumber { apply(edit, actionName: "Bulleted List") }
    }

    func applyTaskListEdit() {
        guard isActiveEditor,
              singleSelectedRange().map({ !locationIsInLeadingFrontMatter($0.location) }) ?? false,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.taskListEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        // Toggling can split or join ordered runs; renumber so the literal
        // markers stay sequential, as one undo step with the toggle.
        withOrderedListRenumber { apply(edit, actionName: "Task List") }
    }

    func applyOrderedListEdit() {
        guard isActiveEditor,
              singleSelectedRange().map({ !locationIsInLeadingFrontMatter($0.location) }) ?? false,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.orderedListEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        // Toggling can split or join ordered runs; renumber so the literal
        // markers stay sequential, as one undo step with the toggle.
        withOrderedListRenumber { apply(edit, actionName: "Numbered List") }
    }

    func applyHeadingLevel(_ level: Int) {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.headingEdit(
                text: textView.string,
                selectedRange: selectedRange,
                level: level
              ) else {
            return
        }

        apply(edit, actionName: level == 0 ? "Paragraph" : "Heading \(level)")
    }
}
