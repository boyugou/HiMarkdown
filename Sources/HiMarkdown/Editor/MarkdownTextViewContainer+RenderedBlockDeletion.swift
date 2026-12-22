import AppKit

extension MarkdownTextViewContainer {
    /// The first delete command selects the rendered block. Its selection
    /// covers the visible block only, so the adjoining paragraphs stay clear.
    func handleRenderedBlockDeletion(forward: Bool, crossesBlankLines: Bool = false) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange() else { return false }
        let source = sourceTextStorage.string as NSString
        let presentation = MarkdownRenderedBlockDeletion.Presentation(
            fencedBlock: { self.currentFencedBlock(at: $0, opening: $1, source: source) },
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

    private func currentFencedBlock(at marker: Int, opening: Bool, source: NSString) -> NSRange? {
        if lastRenderedTextVersion == textVersion, let blocks = lastRenderedReparseBlocks {
            return MarkdownFencedBlockDeletion.blockRange(
                at: marker, opening: opening, source: source, sourceOrderedBlocks: blocks, index: lastRenderedBlockIndex
            )
        }
        let document = currentParsedDocument(source: sourceTextStorage.string)
        return MarkdownFencedBlockDeletion.blockRange(
            at: marker, opening: opening, source: source,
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
