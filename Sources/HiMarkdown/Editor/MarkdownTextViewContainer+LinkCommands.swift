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
        guard let selectedRange = singleSelectedRange(), allowsInlineProseFormatting(in: selectedRange),
              allowsFormat(.link) else { return }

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
            let link = MarkdownLinkPaste.link(plainLabel: label, address: pastedURL)
            return replaceFormattedSelection(in: range, with: link, actionName: "Paste Link", revealSelection: true)
        }

        let source = textView.string as NSString
        guard let edit = MarkdownLinkPaste.edit(
            address: pastedURL, over: selectionPlan.sourceRanges, in: source, links: linkCommandSpans(in: source)
        ) else { return false }
        if !edit.replacements.isEmpty {
            applyStructuredReplacements(
                edit.replacements,
                selectedRangeAfterEdit: NSRange(location: edit.caret, length: 0),
                actionName: "Paste Link",
                revealsSelectionAfterEdit: true
            )
        }
        return true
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
        MarkdownExistingLink.enclosing(selection, in: source, spans: spans, includesMarkup: includesMarkup)
    }

    static func supportedPastedURLString(from pasteboard: NSPasteboard) -> String? {
        MarkdownLinkPaste.address(in: pasteboard.string(forType: .string))
    }
}
