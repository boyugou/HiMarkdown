import AppKit

extension MarkdownTextViewContainer {
    func applyTableOfContentsReturnEdit(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, selection.length == 0, selection.location > 0,
              selection.location <= sourceTextStorage.length,
              textView.hasGeneratedBlockLine(at: selection.location - 1)
                  || sourceTextStorage.character(at: selection.location - 1) == 0x5D,
              singleSelectedRange() == selection else { return false }
        let source = sourceTextStorage.string as NSString
        var start = 0
        var end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: selection)
        guard selection.location == end, end > start,
              isTableOfContentsLine(NSRange(location: start, length: end - start), in: source) else { return false }

        let newline = MarkdownBlockEditor.lineEndingBeforeInsertion(in: source, insertionLocation: end) ?? "\n"
        apply(replacementString: newline, replacementRange: selection,
              selectedRangeAfterEdit: NSRange(location: end + newline.utf16.count, length: 0))
        // Native Return scrolls using the pre-edit glyph geometry. The TOC
        // occupies one tall line, so that scroll can pass the new caret.
        applyMarkdownRendering(preservingSelection: true)
        revealInsertionLineAfterTableOfContents()
        return true
    }
    private func isTableOfContentsLine(_ line: NSRange, in source: NSString) -> Bool {
        if lastRenderedTextVersion == textVersion {
            return sourceTextStorage.attribute(.hiMarkdownTableOfContents, at: line.location, effectiveRange: nil) != nil
        }
        // Paste and Return can both arrive before a scheduled render.
        // Use the actual block so a directive inside code is not treated as a TOC.
        guard MarkdownParser.isTableOfContentsDirectiveLine(source.substring(with: line)) else { return false }
        let parsed = renderer.parse(source as String)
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

}
