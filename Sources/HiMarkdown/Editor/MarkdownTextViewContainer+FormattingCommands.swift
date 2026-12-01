import AppKit

extension MarkdownTextViewContainer {
    @objc func clearFormatting() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownClearFormatter.edit(
                text: textView.string,
                selectedRange: selectedRange,
                document: currentParsedDocument(source: textView.string)
              ) else {
            return
        }

        apply(edit, actionName: "Clear Formatting")
    }

    @objc func applyCodeStyle() {
        applyInlineStyle(.code)
    }

    @objc func applyBlockquoteStyle() {
        applyBlockquoteEdit()
    }

    @objc func applyAlertStyle(_ notification: Notification) {
        guard let raw = notification.object as? String,
              let kind = MarkdownBlock.AlertKind(rawValue: raw) else {
            return
        }
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.alertEdit(
                kind: kind,
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }
        apply(edit, actionName: "Alert")
    }

    @objc func applyCodeBlockStyle() {
        applyCodeBlockEdit()
    }

    @objc func applyInlineMathStyle() {
        applyInlineStyle(.inlineMath)
    }

    @objc func applyMathBlockStyle() {
        applyMathBlockEdit()
    }

    @objc func applyHeadingStyle(_ notification: Notification) {
        guard let level = notification.object as? Int else {
            return
        }

        applyHeadingLevel(level)
    }

    @objc func applyParagraphStyle() {
        applyHeadingLevel(0)
    }

    @objc func applyHeading1Style() {
        applyHeadingLevel(1)
    }

    @objc func applyHeading2Style() {
        applyHeadingLevel(2)
    }

    @objc func applyHeading3Style() {
        applyHeadingLevel(3)
    }

    @objc func promoteHeading() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange() else { return }
        let current = MarkdownHeadingLevelDetector.currentLevel(text: textView.string, selectedRange: selectedRange)
        let target = current == 0 ? 1 : min(current + 1, 6)
        guard target != current else { return }
        applyHeadingLevel(target)
    }

    @objc func demoteHeading() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange() else { return }
        let current = MarkdownHeadingLevelDetector.currentLevel(text: textView.string, selectedRange: selectedRange)
        let target = current <= 1 ? 0 : current - 1
        applyHeadingLevel(target)
    }

    @objc func applyLinkStyle() {
        applyLinkEdit()
    }

    @objc func applyWikilinkStyle() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownInlineEditor.wikilinkEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        apply(edit, actionName: "Wikilink")
    }

    @objc func applyHTMLCommentStyle() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownInlineEditor.htmlCommentEdit(
                text: textView.string,
                selectedRange: selectedRange
              ) else {
            return
        }

        apply(edit, actionName: "Toggle Comment")
    }

    @objc func applyThematicBreakStyle() {
        applyThematicBreakEdit()
    }

    @objc func applyUnorderedListStyle() {
        applyUnorderedListEdit()
    }

    @objc func applyOrderedListStyle() {
        applyOrderedListEdit()
    }

    @objc func applyTaskListStyle() {
        applyTaskListEdit()
    }

    /// Toggles the checkbox of the task-list item on the caret's line — the
    /// keyboard/menu counterpart to clicking the rendered checkbox glyph. No-op
    /// when the caret isn't on a task-list line.
    @objc func toggleTaskCheckboxAtCaret() {
        guard isActiveEditor, let range = singleSelectedRange() else { return }
        _ = toggleTaskListCompletionOnCurrentLine(at: range.location)
    }

    @objc func increaseIndent() {
        guard isActiveEditor else {
            return
        }

        _ = applyIndentationEdit(.indent)
    }

    @objc func decreaseIndent() {
        guard isActiveEditor else {
            return
        }

        _ = applyIndentationEdit(.outdent)
    }

    @objc func applyStrongStyle() {
        applyInlineStyle(.strong)
    }

    @objc func applyEmphasisStyle() {
        applyInlineStyle(.emphasis)
    }

    @objc func applyStrikethroughStyle() {
        applyInlineStyle(.strikethrough)
    }

    @objc func applyHighlightStyle() {
        applyInlineStyle(.highlight)
    }

    @objc func applyUnderlineStyle() {
        if isCommandTargetWindow, let field = textView.activeTableCellField {
            field.applyInlineEdit(MarkdownUnderlineEditor.edit)
            return
        }
        guard isActiveEditor, let selectedRange = singleSelectedRange() else { return }

        // Inside math, underline is `\underline{…}` (core LaTeX) rather than the
        // `<u>…</u>` HTML the Markdown underline command emits, which math can't render.
        if locationIsInMath(selectedRange.location),
           let mathEdit = MarkdownMathInlineFormatEdit.underlineEdit(text: textView.string, selectedRange: selectedRange) {
            apply(mathEdit, actionName: "Underline")
            return
        }

        guard let edit = MarkdownUnderlineEditor.edit(
            text: textView.string,
            selectedRange: selectedRange
        ) else {
            return
        }

        apply(edit, actionName: "Underline")
    }

    private func applyInlineStyle(_ style: MarkdownInlineStyle) {
        // While a table cell is being edited, the in-place field owns first
        // responder, so the document-level commands below would silently no-op
        // (their `isActiveEditor` guard requires the text view). Route the format
        // to the field instead, so ⌘B/⌘I/code/etc. work inside a cell.
        if isCommandTargetWindow, let field = textView.activeTableCellField {
            field.applyInlineEdit { MarkdownInlineEditor.edit(text: $0, selectedRange: $1, style: style) }
            return
        }

        guard isActiveEditor, let selectedRange = singleSelectedRange() else { return }

        // Inside math, bold/italic use LaTeX macros (`\mathbf`/`\mathit`) rather
        // than Markdown `**`/`*`, which aren't valid there. Other styles have no
        // math equivalent and fall through to the normal handling.
        if locationIsInMath(selectedRange.location),
           let mathEdit = MarkdownMathInlineFormatEdit.edit(text: textView.string, selectedRange: selectedRange, style: style) {
            apply(mathEdit, actionName: style.actionName)
            return
        }

        // A selection spanning lines wraps per line (markers stay outside
        // the delimiters; blank lines skip) — one cross-block wrap broke the
        // first line's marker and could not render anyway.
        if let multiLine = MarkdownInlineEditor.multiLineWrapReplacements(
            text: textView.string, selectedRange: selectedRange, style: style
        ) {
            applyStructuredReplacements(
                multiLine.replacements,
                selectedRangeAfterEdit: multiLine.selectedRangeAfterEdit,
                actionName: style.actionName
            )
            return
        }

        guard let edit = MarkdownInlineEditor.edit(
            text: textView.string,
            selectedRange: selectedRange,
            style: style
        ) else {
            return
        }

        apply(edit, actionName: style.actionName)
    }

    private func applyLinkEdit() {
        guard isActiveEditor,
              let selectedRange = singleSelectedRange() else {
            return
        }

        if selectedRange.length > 0, insertLinkFromPasteboard(replacing: selectedRange) {
            return
        }

        guard let edit = MarkdownInlineEditor.linkEdit(
            text: textView.string,
            selectedRange: selectedRange
        ) else {
            return
        }

        apply(edit, actionName: "Link")
    }

}
