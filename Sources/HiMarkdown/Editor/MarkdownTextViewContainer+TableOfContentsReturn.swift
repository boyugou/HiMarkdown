import AppKit

extension MarkdownTextViewContainer {
    func applyTableOfContentsReturnEdit(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, selection.length == 0, selection.location > 0,
              selection.location <= sourceTextStorage.length,
              singleSelectedRange() == selection else { return false }
        let source = sourceTextStorage.string as NSString
        let line = source.lineRange(for: selection)
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        let end = NSMaxRange(content)
        guard selection.location == end, isTableOfContentsLine(content, in: source) else { return false }

        let newline = MarkdownLineEndingInference.inferredNewline(in: source, lineRange: line, insertionLocation: end)
        applyWritingParagraph(MarkdownBlockEdit(
            replacementRange: selection, replacementString: newline,
            selectedRangeAfterEdit: NSRange(location: end + newline.utf16.count, length: 0)
        ))
        // Native Return scrolls using the pre-edit glyph geometry. The TOC
        // occupies one tall line, so that scroll can pass the new caret.
        applyMarkdownRendering(preservingSelection: true)
        revealInsertionLineAfterTableOfContents()
        return true
    }

    func removeEmptyTableOfContentsContinuation() -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0,
              selection.location > 0,
              sourceTextStorage.isSourceLineBreak(at: selection.location - 1) else { return false }
        let source = sourceTextStorage.string as NSString
        let line = source.lineRange(for: selection)
        guard line.location == selection.location,
              MarkdownBlockEditor.lineContentRange(in: source, lineRange: line).length == 0 else { return false }
        let previous = source.lineRange(for: NSRange(location: selection.location - 1, length: 0))
        let directive = MarkdownBlockEditor.lineContentRange(in: source, lineRange: previous)
        guard isTableOfContentsLine(directive, in: source) else { return false }

        // Keep the following separator and return to the end of the directive.
        let end = NSMaxRange(directive)
        apply(
            replacementString: "",
            replacementRange: NSRange(location: end, length: selection.location - end),
            selectedRangeAfterEdit: NSRange(location: end, length: 0)
        )
        applyMarkdownRendering(preservingSelection: true)
        return true
    }

    private func isTableOfContentsLine(_ line: NSRange, in source: NSString) -> Bool {
        guard line.length > 0 else { return false }
        if lastRenderedTextVersion == textVersion {
            return sourceTextStorage
                .attribute(.hiMarkdownTableOfContents, at: line.location, effectiveRange: nil) != nil
        }
        // Paste and Return can both arrive before a scheduled render.
        // Use the actual block so a directive inside code is not treated as a TOC.
        guard MarkdownParser.isTableOfContentsDirectiveLine(source.substring(with: line)) else { return false }
        let parsed = currentParsedDocument(source: source as String)
        return parsed.blocks.contains { $0.kind == .tableOfContents && $0.sourceRange == line }
            && !renderer.tableOfContentsEntries(in: parsed).isEmpty
    }

    func finalEmptyLineFollowsTableOfContents() -> Bool {
        let length = sourceTextStorage.length
        guard length > 0, sourceTextStorage.isSourceLineBreak(at: length - 1) else { return false }
        let source = sourceTextStorage.string as NSString
        let line = source.lineRange(for: NSRange(location: length - 1, length: 0))
        return sourceTextStorage.attribute(.hiMarkdownTableOfContents, at: line.location, effectiveRange: nil) != nil
    }

    fileprivate func captureTerminalContentsTypingAnchor(
        in input: Any,
        replacing replacementRange: NSRange
    ) -> ModeViewportAnchor? {
        guard !sourceCodeMode, !typewriterMode, !isApplyingStructuredEdit, !textView.hasMarkedText(),
              !textView.isPerformingPaste, isActiveEditor, let text = input as? String,
              !text.isEmpty, !text.contains(where: \.isNewline) else { return nil }
        let insertion = NSRange(location: sourceTextStorage.length, length: 0)
        guard singleSelectedRange() == insertion,
              replacementRange.location == NSNotFound || replacementRange == insertion,
              finalEmptyLineFollowsTableOfContents() else { return nil }
        // AppKit can change the document's trailing inset when the empty
        // fragment becomes a text line. Keep the writing position through
        // the native insert and the following styled layout.
        return captureModeViewportAnchor()
    }
}

extension MarkdownTextView {
    func preservingTerminalContentsViewport(for input: Any, replacing replacementRange: NSRange, insert: () -> Void) {
        let container = markdownContainer
        let anchor = container?.captureTerminalContentsTypingAnchor(in: input, replacing: replacementRange)
        let previousVersion = container?.textVersion
        insert()
        if let anchor, let container, container.textVersion != previousVersion,
           let selection = container.singleSelectedRange() {
            container.writingViewportAnchor = (container.textVersion, selection, anchor)
            container.applyMarkdownRendering(preservingSelection: true)
        }
    }
}
