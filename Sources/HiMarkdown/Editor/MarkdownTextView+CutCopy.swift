import AppKit

extension MarkdownTextView {
    override func copy(_ sender: Any?) {
        copyMarkdown(to: .general)
    }

    func copyMarkdown(to pasteboard: NSPasteboard) {
        guard let plan = selectionReplacementPlan(replacementLength: 0) else {
            return
        }

        let plain = UserDefaults.standard.bool(forKey: EditorPreferences.copyPlainTextByDefaultKey)
        if plain, let text = plainCopyContent(for: plan.sourceRanges) {
            MarkdownClipboardCommands.writePlainText(text.text, isTabular: text.isTabular, to: pasteboard)
            return
        }
        if plan.sourceRanges.contains(where: { $0.length > 0 }) {
            if let selected = selectedSourceForPasteboard(using: plan) {
                MarkdownClipboardCommands.writePlainText(selected, to: pasteboard)
            }
            return
        }

        guard markdownContainer?.writingParagraph(in: selectedRange()) == nil else { return }
        // Line-wise Copy always includes a terminator, even at the end of a file.
        if let lineText = MarkdownLinewiseEdit.lineCopyText(text: string, cursorLocation: selectedRange().location) {
            let source = string as NSString
            let line = source.lineRange(for: selectedRange())
            if plain, let result = plainCopyContent(for: [line]) {
                let suffix = (lineText as NSString).substring(from: line.length)
                MarkdownClipboardCommands.writePlainText(
                    result.text + suffix,
                    isTabular: result.isTabular,
                    to: pasteboard
                )
            } else {
                MarkdownClipboardCommands.writePlainText(lineText, to: pasteboard)
            }
        }
    }

    override func cut(_ sender: Any?) {
        guard markdownContainer != nil else { return super.cut(sender) }
        cutMarkdown(to: .general)
    }

    func cutMarkdown(to pasteboard: NSPasteboard) {
        guard isEditable else { return }
        guard let deletionPlan = selectionReplacementPlan(replacementLength: 0) else {
            return
        }

        // Capture the outgoing text first, but replace the user's clipboard
        // only AFTER the deletion actually applied (`textVersion` moved): the
        // structured-edit path validates and silently declines, and a cut
        // that removed nothing must not destroy whatever the clipboard held.
        if deletionPlan.sourceRanges.contains(where: { $0.length > 0 }) {
            guard let selectedSource = selectedSourceForPasteboard(using: deletionPlan) else { return }
            let versionBefore = markdownContainer?.textVersion
            if markdownContainer?.deleteSelectedSource(using: deletionPlan) != true {
                deleteSelectedSource(using: deletionPlan)
            }
            if versionBefore == nil || markdownContainer?.textVersion != versionBefore {
                MarkdownClipboardCommands.writePlainText(selectedSource, to: pasteboard)
            }
            return
        }

        // Empty selection → cut the whole line the caret sits on, reusing the
        // line-deletion edit (which trims the dangling newline at document end).
        if let container = markdownContainer, container.writingParagraph(in: selectedRange()) == nil,
           let lineText = MarkdownLinewiseEdit.lineCopyText(text: string, cursorLocation: selectedRange().location),
           let edit = MarkdownLineDeletionEdit.edit(text: string, selectedRange: selectedRange()) {
            let versionBefore = container.textVersion
            container.applyLineDeletion(edit, actionName: "Cut")
            if container.textVersion != versionBefore {
                MarkdownClipboardCommands.writePlainText(lineText, to: pasteboard)
            }
        }
    }
}
