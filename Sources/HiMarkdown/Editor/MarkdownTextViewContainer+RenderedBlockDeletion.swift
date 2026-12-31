import AppKit

extension MarkdownTextViewContainer {
    /// There is no actual newline to delete on a writing line reached by
    /// navigation. A native backspace there would take one character out of
    /// a concealed delimiter and possibly reparse the rest of the document.
    func selectBlockAtWritingEdge(deleting range: NSRange) -> Bool {
        let length = sourceTextStorage.length
        guard range.length > 0, range.location == 0 || NSMaxRange(range) == length || navigatedBlockEdge != nil,
              !textView.hasMarkedText(), textView.formattedComposition == nil,
              let caret = singleSelectedRange(), caret.length == 0,
              caret.location == range.location || caret.location == NSMaxRange(range),
              writingParagraph(in: caret) != nil,
              let block = blockAtWritingEdge(caret.location) else { return false }
        textView.setSelectedRange(block)
        return true
    }

    func blockAtWritingEdge(_ location: Int) -> NSRange? {
        let source = sourceTextStorage.string as NSString
        guard (0...source.length).contains(location), source.length > 0 else { return nil }
        if location == 0 { return textView.renderedBlockRange(at: 0) }
        guard location == source.length || sourceTextStorage.isSourceLineBreak(at: location),
              !sourceTextStorage.isSourceLineBreak(at: location - 1) else { return nil }
        let index = location - 1
        if let block = textView.renderedBlockRange(at: index), NSMaxRange(block) == location { return block }
        let line = source.lineRange(for: NSRange(location: index, length: 0))
        let marker = source.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, options: .backwards, range: line)
        guard marker.location != NSNotFound else { return nil }
        switch source.character(at: marker.location) {
        case 0x60, 0x7E, 0x24: // Backtick, tilde or display math. Verify the matching opener.
            return currentFencedBlock(at: marker.location, matching: .closing, source: source)
        default:
            return nil
        }
    }

    /// A real empty line can become a projected writing line after deletion.
    /// Keep its side of the block even if no source character remains there.
    func removeBreakBesideBlock(in range: NSRange) -> Bool {
        guard !sourceCodeMode, range.length > 0, !textView.hasMarkedText(),
              !textView.isPerformingDrop, textView.formattedComposition == nil,
              textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true,
              MarkdownSelectionRangeValidator.isValid(range, sourceLength: sourceTextStorage.length),
              sourceTextStorage.isSourceLineBreak(at: range.location) else { return false }

        if range.location > 0, NSMaxRange(range) == sourceTextStorage.length {
            textView.prepareForBlockNavigation()
            guard blockAtWritingEdge(range.location) != nil else { return false }
            removeBreakReturningToBlock(range)
            return true
        }

        // Forward Delete on the first empty line leaves the first code
        // character under the caret, never the opening delimiter.
        if range.location == 0, range.length <= 2 {
            let source = sourceTextStorage.string as NSString
            guard range == source.lineRange(for: range) else { return false }
            textView.prepareForBlockNavigation()
            guard let first = firstEditableRow(after: range, source: source) else { return false }
            applyStructuredReplacements(
                [(range: range, replacement: "")],
                selectedRangeAfterEdit: NSRange(location: first - range.length, length: 0),
                revealsSelectionAfterEdit: true
            )
            return true
        }
        return false
    }

    private func firstEditableRow(after emptyLine: NSRange, source: NSString) -> Int? {
        let start = NSMaxRange(emptyLine)
        if let first = textView.codeFenceContentRedirect(forCharacterIndex: start), first >= start {
            return first
        }
        // Display math and diagrams reserve a picture while unfocused.
        // Their first editable row has no code-panel edge attribute.
        let opener = source.lineRange(for: NSRange(location: start, length: 0))
        guard let marker = MarkdownFencedBlockDeletion.openingMarker(in: opener, source: source),
              let block = currentFencedBlock(at: marker, matching: .opening, source: source),
              NSMaxRange(block) > NSMaxRange(opener) else { return nil }
        let closer = source.lineRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0))
        guard NSMaxRange(opener) < closer.location else { return nil }
        return NSMaxRange(opener)
    }

    func removeBreakReturningToBlock(_ range: NSRange) {
        applyStructuredReplacements(
            [(range: range, replacement: "")],
            selectedRangeAfterEdit: NSRange(location: range.location, length: 0),
            revealsSelectionAfterEdit: true, writingEdgeAfterEdit: range.location
        )
        applyMarkdownRendering(preservingSelection: true)
    }

    /// The first delete command selects the rendered block. Its selection
    /// covers the visible block only, so the adjoining paragraphs stay clear.
    func handleRenderedBlockDeletion(forward: Bool, crossesBlankLines: Bool = false) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange() else { return false }
        let source = sourceTextStorage.string as NSString
        let presentation = MarkdownRenderedBlockDeletion.Presentation(
            fencedBlock: { self.currentFencedBlock(at: $0, matching: $1 ? .opening : .closing, source: source) },
            renderedBlock: { self.currentRenderedBlock(at: $0, selection: selection) },
            image: { self.currentDrawnImage(at: $0, selection: selection) }
        )
        switch MarkdownRenderedBlockDeletion.action(
            in: source, selection: selection, forward: forward, crossesBlankLines: crossesBlankLines,
            presentation: presentation
        ) {
        case .select(let block):
            textView.setSelectedRange(block)
        case .remove(let edit):
            textView.breakUndoCoalescing()
            apply(edit)
            textView.breakUndoCoalescing()
        case nil:
            return false
        }
        return true
    }

    func currentFencedBlock(at marker: Int, matching edge: MarkdownCodeFenceEdge? = nil, source: NSString) -> NSRange? {
        if lastRenderedTextVersion == textVersion, let blocks = lastRenderedReparseBlocks {
            return MarkdownFencedBlockDeletion.blockRange(
                at: marker, matching: edge, source: source, sourceOrderedBlocks: blocks, index: lastRenderedBlockIndex
            )
        }
        let document = currentParsedDocument(source: sourceTextStorage.string)
        return MarkdownFencedBlockDeletion.blockRange(
            at: marker, matching: edge, source: source,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        )
    }

    private func currentDrawnImage(at location: Int, selection: NSRange) -> NSRange? {
        guard let image = MarkdownRenderedBlockDeletion.drawnImageRange(at: location, in: sourceTextStorage)
        else { return nil }
        guard lastRenderedTextVersion != textVersion else { return image }
        applyMarkdownRendering(preservingSelection: true)
        guard lastRenderedTextVersion == textVersion, singleSelectedRange() == selection else { return nil }
        return MarkdownRenderedBlockDeletion.drawnImageRange(at: location, in: sourceTextStorage)
    }

    private func currentRenderedBlock(at location: Int, selection: NSRange) -> NSRange? {
        guard let candidate = textView.renderedBlockRange(at: location) else { return nil }
        guard lastRenderedTextVersion != textVersion else { return candidate }
        // TextKit can inherit a grid's attributes while replacing its source.
        // Resolve this boundary against the current presentation.
        applyMarkdownRendering(preservingSelection: true)
        guard lastRenderedTextVersion == textVersion, singleSelectedRange() == selection else { return nil }
        return textView.renderedBlockRange(at: location)
    }
}
