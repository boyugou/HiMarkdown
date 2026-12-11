import AppKit

extension MarkdownTextViewContainer {
    @objc func openCurrentLink() {
        guard isActiveEditor,
              let range = singleSelectedRange() else {
            return
        }

        if openLink(at: range.location) {
            return
        }

        guard range.length == 0, range.location > 0 else {
            return
        }

        _ = openLink(at: range.location - 1)
    }

    func insertLink(destination: String, replacing selectedRange: NSRange) -> Bool {
        guard let edit = MarkdownInlineEditor.linkEdit(
            text: textView.string,
            selectedRange: selectedRange,
            destination: destination
        ) else {
            return false
        }

        apply(edit, actionName: "Link")
        return true
    }

    func insertLinkFromPasteboard(replacing selectedRange: NSRange, pasteboard: NSPasteboard = .general) -> Bool {
        guard let pastedURL = Self.supportedPastedURLString(from: pasteboard) else {
            return false
        }

        return insertLink(destination: pastedURL, replacing: selectedRange)
    }

    func insertLinkFromPasteboard(
        replacing selectionPlan: MarkdownSelectionReplacementPlan,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let pastedURL = Self.supportedPastedURLString(from: pasteboard) else {
            return false
        }
        if selectionPlan.sourceRanges.count == 1, let range = selectionPlan.sourceRanges.first,
           formattedSelection(in: range)?.replacing(with: pastedURL) != nil {
            guard let label = textView.plainCopyText(for: [range]), !label.isEmpty,
                  !label.contains(where: \.isNewline) else { return false }
            let literal = label.reduce(into: "") { result, character in
                if ["\\", "[", "]"].contains(character) { result.append("\\") }
                result.append(character)
            }
            let link = "[\(literal)](\(MarkdownInlineEditor.markdownDestinationLiteral(pastedURL)))"
            return replaceFormattedSelection(in: range, with: link, actionName: "Paste Link", revealSelection: true)
        }

        var edits: [(range: NSRange, replacement: String)] = []
        let source = textView.string as NSString
        for range in selectionPlan.sourceRanges where range.length > 0 {
            let selectedText = source.substring(with: range)
            // A link label must be inline with balanced brackets. A multi-line
            // selection (a blank line terminates link text), or one containing a
            // `[`/`]`, would emit broken `[...](...)` where the URL leaks as plain
            // text — so fall back to a normal paste in those cases.
            if selectedText.contains(where: { $0.isNewline }) || selectedText.contains("[") || selectedText.contains("]") {
                return false
            }
            let replacement = "[\(selectedText)](\(MarkdownInlineEditor.markdownDestinationLiteral(pastedURL)))"
            edits.append((range, replacement))
        }

        guard !edits.isEmpty else {
            return false
        }

        let replacementLengths = edits.map { ($0.replacement as NSString).length }
        let finalSelection = selectionPlan.finalSelectionForVariableReplacements(lengthsInSourceOrder: replacementLengths)
        applyStructuredReplacements(edits, selectedRangeAfterEdit: finalSelection, actionName: "Paste Link", revealPastedSelection: true)
        return true
    }

    static func supportedPastedURLString(from pasteboard: NSPasteboard) -> String? {
        guard let pastedText = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: pastedText),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "file"].contains(scheme) else {
            return nil
        }

        return pastedText
    }
}
