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

    @objc func applyLinkStyle() {
        guard isActiveEditor else { return }
        textView.commitInputMethodComposition()
        guard let selectedRange = singleSelectedRange(), allowsInlineProseFormatting(in: selectedRange) else {
            return
        }

        let source = textView.string as NSString
        let spans = linkCommandSpans(in: source)
        if let link = existingLink(for: selectedRange, in: source, spans: spans, includesMarkup: true) {
            presentExistingLinkEditor(for: link, selection: selectedRange)
            return
        }

        let probe = selectedRange.length == 0 && selectedRange.location < source.length
            ? NSRange(location: selectedRange.location, length: 1)
            : selectedRange
        guard !currentParsedDocument(source: source as String).overlapsLiteralSource(probe),
              !spans.contains(where: {
                  let intersection = NSIntersectionRange($0.sourceRange, selectedRange)
                  return intersection.length > 0 && intersection != $0.sourceRange
              }) else { return }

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

    func insertLink(destination: String, replacing selectedRange: NSRange) -> Bool {
        guard allowsInlineProseFormatting(in: selectedRange),
              let edit = MarkdownInlineEditor.linkEdit(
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
        guard let first = selectionPlan.sourceRanges.first,
              let last = selectionPlan.sourceRanges.last else { return false }
        let code = inlineCodeSpans(touching: NSUnionRange(first, last))
        guard !selectionPlan.sourceRanges.contains(where: { range in
            code.contains { MarkdownInlineCodeEdit.touches(range, span: $0) }
        }) else { return false }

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

        let source = textView.string as NSString
        let spans = linkCommandSpans(in: source)
        var edits: [(range: NSRange, replacement: String)] = []
        var visited = Set<NSRange>()
        var delta = 0
        var cursor: NSRange?
        for range in selectionPlan.sourceRanges where range.length > 0 {
            let edit: MarkdownInlineEdit
            if let link = existingLink(for: range, in: source, spans: spans) {
                guard visited.insert(link.span.sourceRange).inserted else { continue }
                let label = link.containsLabel(range) ? range : link.span.contentRange
                if link.destination.isLiterallyEqual(to: pastedURL) {
                    cursor = NSRange(location: NSMaxRange(label) + delta, length: 0)
                    continue
                }
                guard let change = link.updatingDestination(to: pastedURL, source: source, selection: label)
                else { return false }
                edit = change
            } else {
                // Don't wrap part of a link plus surrounding text in a new
                // link. A normal paste keeps its ordinary text semantics.
                guard !spans.contains(where: { NSIntersectionRange($0.sourceRange, range).length > 0 })
                else { return false }
                let selectedText = source.substring(with: range)
                guard !selectedText.contains(where: { $0.isNewline || $0 == "[" || $0 == "]" }),
                      let insertion = MarkdownInlineEditor.linkEdit(
                          text: source as String, selectedRange: range, destination: pastedURL
                      ) else { return false }
                edit = insertion
            }
            edits.append((edit.replacementRange, edit.replacementString))
            cursor = NSRange(location: NSMaxRange(edit.selectedRangeAfterEdit) + delta, length: 0)
            delta += edit.replacementString.utf16.count - edit.replacementRange.length
        }

        if let cursor, !edits.isEmpty {
            applyStructuredReplacements(
                edits,
                selectedRangeAfterEdit: cursor,
                actionName: "Paste Link",
                revealsSelectionAfterEdit: true
            )
        }
        return !edits.isEmpty || !visited.isEmpty
    }

    func linkCommandSpans(in source: NSString) -> [MarkdownSpan] {
        let text = source as String
        let document = currentParsedDocument(source: text)
        let nested: [MarkdownSpan]
        if lastRenderedTextVersion == textVersion, let cached = lastRenderedNestedLinkSpans {
            nested = cached
        } else {
            nested = MarkdownParser(syntaxOptions: syntaxOptions).nestedLinkSpans(text, blocks: document.blocks)
        }
        let literal = document.spans.filter { $0.kind == .inlineMath || $0.kind == .code }
        return (document.spans + nested).filter { span in
            guard case .link = span.kind else { return false }
            return !literal.contains {
                NSIntersectionRange($0.sourceRange, span.sourceRange) == span.sourceRange
            }
        }
    }

    func existingLink(
        for selection: NSRange, in source: NSString, spans: [MarkdownSpan], includesMarkup: Bool = false
    ) -> MarkdownExistingLink? {
        var automatic: MarkdownExistingLink?
        for span in spans {
            let label = span.contentRange
            let withinLabel = selection.location >= label.location && NSMaxRange(selection) <= NSMaxRange(label)
            let withinMarkup = includesMarkup && NSLocationInRange(selection.location, span.sourceRange)
                && NSMaxRange(selection) <= NSMaxRange(span.sourceRange)
            guard withinLabel || withinMarkup || selection == span.sourceRange,
                  let link = MarkdownExistingLink(span: span, source: source) else { continue }
            if link.canRemove { return link }
            automatic = link
        }
        return automatic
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
