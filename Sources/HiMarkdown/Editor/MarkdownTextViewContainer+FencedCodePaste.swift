import AppKit

extension MarkdownTextViewContainer {
    func pasteFenceBoundaryReplacements(
        in source: NSString, for replacements: [(range: NSRange, replacement: String)]
    ) -> [(range: NSRange, replacement: String)] {
        guard !sourceCodeMode, let first = replacements.first, let last = replacements.last else { return [] }
        let blocks: [MarkdownBlock]
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion,
           lastRenderedSnapshot?.syntaxOptions == syntaxOptions {
            let renderedBlocks = lastRenderedReparseBlocks ?? document.blocks
            // An open block's parsed source range excludes its final line
            // ending, but a paste at EOF is still inside the code body.
            let start = max(0, first.range.location - 2)
            let envelope = NSRange(location: start, length: NSMaxRange(last.range) - start)
            let indices = lastRenderedBlockIndex?.candidateIndices(touching: envelope) ?? renderedBlocks.indices
            blocks = Array(renderedBlocks[indices])
        } else {
            guard MarkdownFencedCodePaste.couldCreateCloser(in: source, replacementsInSourceOrder: replacements) else { return [] }
            blocks = renderer.parse(source as String).blocks
        }
        return MarkdownFencedCodePaste.boundaryReplacements(in: source, blocks: blocks, replacementsInSourceOrder: replacements)
    }
}
