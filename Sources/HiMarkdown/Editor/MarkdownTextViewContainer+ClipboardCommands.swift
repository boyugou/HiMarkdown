import AppKit
import MarkdownExport

extension MarkdownTextViewContainer {
    @objc func copyAsPlainText() {
        guard isActiveEditor,
              let plain = selectedPlainTextForCopy() else {
            return
        }

        MarkdownClipboardCommands.writePlainText(plain.text, isTabular: plain.isTabular)
    }

    @objc func copyAsHTML() {
        guard isActiveEditor,
              let markdown = selectedMarkdownForCopy() else {
            return
        }

        let html = MarkdownHTMLExporter.htmlBody(from: markdown, syntaxOptions: syntaxOptions)
        guard let plain = selectedPlainTextForCopy() else { return }
        MarkdownClipboardCommands.writeHTML(html, plainText: plain.text, isTabular: plain.isTabular)
    }

    /// Copies the selection's rendered HTML markup as *plain text* (the literal
    /// `<h1>…` source), unlike `copyAsHTML` which writes the HTML pasteboard
    /// flavor for formatted paste. Lets the markup be pasted into a code editor
    /// or CMS field.
    @objc func copyAsHTMLCode() {
        guard isActiveEditor,
              let markdown = selectedMarkdownForCopy() else {
            return
        }

        let html = MarkdownHTMLExporter.htmlBody(from: markdown, syntaxOptions: syntaxOptions)
        MarkdownClipboardCommands.writePlainText(html)
    }

    /// Copies the fenced code block at the caret (content only, no fences) to
    /// the pasteboard as plain text. No-op when the caret is not in a code block.
    @objc func copyCodeBlock() {
        guard isActiveEditor,
              let range = singleSelectedRange(),
              let content = MarkdownCodeBlockExtractor.codeBlockContent(
                  text: textView.string, cursorLocation: range.location, syntaxOptions: syntaxOptions
              ) else {
            return
        }

        MarkdownClipboardCommands.writePlainText(content)
    }

    @objc func pasteAsPlainText() {
        guard isActiveEditor,
              let plain = MarkdownClipboardCommands.currentPasteboardPlainText() else {
            return
        }

        replaceSelectedRanges(with: plain)
    }

    func pastePlainText(from pasteboard: NSPasteboard = .general) -> Bool {
        guard let plain = pasteboard.string(forType: .string) ?? MarkdownClipboardCommands
            .tabularText(from: pasteboard) else {
            return false
        }

        replaceSelectedRanges(with: plain)
        return true
    }

    func pasteSanitizedIntoCell(_ field: MarkdownTableCellField, from pasteboard: NSPasteboard = .general) -> Bool {
        guard let plain = pasteboard.string(forType: .string) ?? MarkdownClipboardCommands
            .tabularText(from: pasteboard) else {
            return false
        }

        let sanitized = MarkdownTablePaste.sanitizeForSingleCell(plain)
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertText(sanitized, replacementRange: editor.selectedRange())
        } else {
            field.stringValue = sanitized
        }
        return true
    }

    /// Select one clipboard representation for the whole operation. HTML tables
    /// retain their links and styles. A generic HTML wrapper can lose columns.
    func pasteFormattedText(from pasteboard: NSPasteboard = .general) -> Bool {
        lazy var literal = pasteNeedsLiteralTextAtAnySelection()
        let html = pasteboard.string(forType: .html)
        let fragment = html.flatMap { literal ? nil : HTMLToMarkdown.convertFragment($0) }
        if let fragment, fragment.containsTable {
            guard singleSelectedRange() != nil else { return false }
            if fragment.markdown.hasPrefix("|") { insertTableBlock(fragment.markdown) }
            else { replaceSelectedRanges(with: fragment.markdown) }
            return true
        }
        if singleSelectedRange() != nil {
            let typed = MarkdownClipboardCommands.tabularText(from: pasteboard)
            if let plain = typed ?? pasteboard.string(forType: .string),
               let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: plain, explicitFormat: typed != nil),
               !literal {
                insertTableBlock(table)
                return true
            }
        }
        guard let fragment else { return false }
        replaceSelectedRanges(with: fragment.markdown)
        return true
    }

    /// Inserts a multi-line table block at the selection, guaranteeing it stays
    /// a standalone block: a leading line break when the caret isn't at the
    /// start of a line, and a trailing blank line so the block closes and the
    /// following text isn't absorbed into the last row. Mirrors the surrounding
    /// handling in `insertTableScaffold`.
    private func insertTableBlock(_ table: String) {
        guard let range = singleSelectedRange(),
              let edit = MarkdownTablePaste.insertionEdit(
                  table: table,
                  in: textView.string as NSString,
                  selection: range,
                  preferredEnding: preferredLineEnding
              )
        else { return }
        apply(edit, actionName: "Paste")
    }

    func pasteNeedsLiteralTextAtAnySelection() -> Bool {
        textView.selectedRanges.contains { pasteNeedsLiteralText(at: $0.rangeValue.location) }
    }

    private func pasteNeedsLiteralText(at location: Int) -> Bool {
        if sourceCodeMode { return true }
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion,
           lastRenderedSnapshot?.syntaxOptions == syntaxOptions {
            let caret = NSRange(location: location, length: 0)
            let blocks = lastRenderedReparseBlocks ?? document.blocks
            let spans = lastRenderedSourceOrderedSpans ?? document.spans
            let nearbyBlocks = lastRenderedBlockIndex?.candidateIndices(touching: caret) ?? blocks.indices
            let nearbySpans = lastRenderedSpanIndex?.candidateIndices(touching: caret) ?? spans.indices
            let neighboringBlocks = Array(blocks[nearbyBlocks])
            return Self.locationIsInCode(location, blocks: neighboringBlocks, spans: Array(spans[nearbySpans]))
                || locationIsInMath(location)
                || (neighboringBlocks.contains { block in
                    switch block.kind {
                    case .quote, .alert: true
                    default: false
                    }
                } && MarkdownFencedCodePaste.containsQuotedCode(
                    at: location, source: document.source as NSString, sourceOrderedBlocks: blocks
                ))
        }
        let document = renderer.parse(textView.string)
        return Self.locationIsInCode(location, blocks: document.blocks, spans: document.spans)
            || Self.locationIsInMath(location, blocks: document.blocks, spans: document.spans)
            || MarkdownFencedCodePaste.containsQuotedCode(
                at: location, source: document.source as NSString, sourceOrderedBlocks: document.blocks
            )
    }

    @objc func copyFilePath() {
        guard isActiveEditor,
              let documentURL else {
            return
        }

        MarkdownClipboardCommands.writePlainText(documentURL.path)
    }

    @objc func revealFileInFinder() {
        guard isActiveEditor else {
            return
        }

        DocumentFileLocationCommands.revealInFinder(
            documentURL: documentURL,
            reveal: revealDocumentInFinder
        )
    }

    @objc func shareFile() {
        guard isActiveEditor else {
            return
        }

        DocumentFileLocationCommands.share(documentURL: documentURL) { [weak self] url in
            guard let self else { return }
            shareDocument(url, self)
        }
    }

    /// Default `shareDocument` implementation: an `NSSharingServicePicker`
    /// anchored to the container view's own bounds, so it appears attached to
    /// the editor rather than floating at a fixed screen point.
    static func shareURLFromPicker(_ url: URL, anchor: NSView) {
        let picker = NSSharingServicePicker(items: [url])
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    private func selectedPlainTextForCopy() -> (text: String, isTabular: Bool)? {
        guard let plan = textView.selectionReplacementPlan(replacementLength: 0) else { return nil }
        return textView.plainCopyContent(for: plan.sourceRanges)
    }

    private func selectedMarkdownForCopy() -> String? {
        let source = textView.string as NSString
        guard let plan = MarkdownSelectionReplacementPlan(
            ranges: textView.selectedRanges.map(\.rangeValue),
            replacementLength: 0,
            sourceLength: source.length
        ) else { return nil }

        return textView.selectedSourceForPasteboard(using: plan)
    }

    func deleteSelectedSource(using plan: MarkdownSelectionReplacementPlan) -> Bool {
        let replacements = plan.sourceRanges
            .filter { $0.length > 0 }
            .map { (range: $0, replacement: "") }
        guard !replacements.isEmpty else {
            return false
        }
        if replacements.count == 1,
           deleteListItemCode(in: replacements[0].range, actionName: "Cut")
           || replaceSelectedLines(in: replacements[0].range, with: "", actionName: "Cut") {
            return true
        }
        if replaceFormattedSelections(replacements, actionName: "Cut", leavesCaretAtFirstChange: true) { return true }

        let selectionLocation = plan.sourceRanges.map(\.location).min() ?? 0
        applyStructuredReplacements(
            replacements,
            selectedRangeAfterEdit: NSRange(location: selectionLocation, length: 0),
            actionName: "Cut"
        )
        return true
    }

    private func replaceSelectedRanges(with replacement: String, actionName: String = "Paste") {
        let source = textView.string as NSString
        let ranges = textView.selectedRanges.map(\.rangeValue)
        guard ranges.allSatisfy({ MarkdownBlockEditor.isValidSelectionRange($0, in: source) }) else { return }
        let sanitized = MarkdownPasteSanitizer.stripInvisibleControlCharacters(replacement)
        let replacementStrings = plainTextReplacements(
            pasteboardText: normalizedPlainTextForPaste(sanitized),
            selectedRangeCount: ranges.count
        )
        guard let firstReplacement = replacementStrings.first,
              let plan = MarkdownSelectionReplacementPlan(
                  ranges: ranges,
                  replacementLength: (firstReplacement as NSString).length,
                  sourceLength: source.length
              ) else { return }

        let replacements = zip(plan.sourceRanges, replacementStrings)
            .map { (range: $0.0, replacement: $0.1) }
        if replacements.count == 1,
           replaceSelectedLines(in: replacements[0].range, with: replacements[0].replacement, actionName: actionName) {
            return
        }
        if replaceFormattedSelections(
            replacements,
            actionName: actionName,
            revealSelection: true,
            protectsCodeFences: true
        ) {
            return
        }
        let replacementLengths = replacementStrings.map { $0.utf16.count }
        guard let caret = plan.finalSelectionForVariableReplacements(lengthsInSourceOrder: replacementLengths),
              let finalEdit = plan.sourceRanges.last else { return }
        applyPasteReplacements(replacements, caret: caret, anchoredAt: finalEdit.location, actionName: actionName)
    }

    private func plainTextReplacements(
        pasteboardText: String,
        selectedRangeCount: Int
    ) -> [String] {
        // Split on line boundaries treating CRLF as a single separator. A
        // `CharacterSet.newlines` split breaks "\r\n" into two pieces, so an
        // N-caret paste of N CRLF-separated lines counted 2N-1 lines and fell
        // back to pasting the whole blob at every caret. `Character.isNewline`
        // treats "\r\n" as one grapheme, so the per-caret distribution is right.
        if selectedRangeCount == 1 { return [pasteboardText] }
        let lines = pasteboardText
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
            .map(String.init)
        if lines.count == selectedRangeCount {
            return lines
        }
        return Array(repeating: pasteboardText, count: selectedRangeCount)
    }

    private func normalizedPlainTextForPaste(_ text: String) -> String {
        guard let lineEnding = pasteLineEnding() else {
            return text
        }

        return lineEnding.normalizedTextForSaving(text)
    }

    private func pasteLineEnding() -> LineEnding? {
        if preferredLineEnding.stringValue != nil {
            return preferredLineEnding
        }

        let currentLineEnding = LineEnding.detect(in: textView.string)
        if currentLineEnding.stringValue != nil {
            return currentLineEnding
        }
        // No single line-ending style to honor. A `.none` document (empty or a
        // single line) has no convention yet, so normalize pasted CR/CRLF to LF
        // rather than letting raw carriage returns silently establish the
        // document's style. A genuinely mixed document is left untouched so the
        // paste keeps its own endings.
        return currentLineEnding == .none ? .lf : nil
    }
}
