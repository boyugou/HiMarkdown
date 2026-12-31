import AppKit

extension MarkdownTextViewContainer {
    /// There is no actual newline to delete on a writing line reached by
    /// navigation. A native backspace there would take one character out of
    /// a concealed delimiter and possibly reparse the rest of the document.
    func selectBlockAtWritingEdge(deleting range: NSRange) -> Bool {
        let length = sourceTextStorage.length
        guard range.length > 0, range.location == 0 || NSMaxRange(range) == length,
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
        guard source.length > 0, location == 0 || location == source.length else { return nil }
        let index = min(location, source.length - 1)
        if let block = textView.renderedBlockRange(at: index) { return block }
        guard location == source.length, textView.codeFenceEdge(at: location) == .closing else { return nil }
        let line = source.lineRange(for: NSRange(location: index, length: 0))
        let marker = source.rangeOfCharacter(from: .whitespaces.inverted, options: .backwards, range: line)
        guard marker.location != NSNotFound else { return nil }
        return currentFencedBlock(at: marker.location, matching: .closing, source: source)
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
