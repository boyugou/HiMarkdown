import AppKit

extension MarkdownTextViewContainer {
    /// Paste may repair an inline span at one caret and a code fence at
    /// another. Apply the Markdown edits and both repairs in one undo step.
    func applyPasteReplacements(
        _ replacements: [(range: NSRange, replacement: String)], caret: NSRange,
        anchoredAt sourceLocation: Int, actionName: String?
    ) {
        let source = textView.string as NSString
        let plan = fencePastePlan(in: source, for: replacements)
        guard let inline = inlineCodePastePlan(in: source, for: plan?.contents ?? replacements) else { return }
        let contents = inline.contents
        let boundaries = (plan?.boundaries ?? []) + inline.boundaries
        let prefixShift = zip(replacements, contents).reduce(0) { shift, pair in
            guard pair.0.range.location <= sourceLocation else { return shift }
            return shift + pair.1.replacement.utf16.count - pair.0.replacement.utf16.count
        }
        let markerShift = boundaryDelta(before: sourceLocation, for: boundaries)
        applyStructuredReplacements(
            contents + boundaries,
            selectedRangeAfterEdit: NSRange(location: caret.location + prefixShift + markerShift, length: caret.length),
            actionName: actionName, revealsSelectionAfterEdit: true
        )
    }

    private func fencePastePlan(
        in source: NSString, for replacements: [MarkdownFencedCodePaste.Replacement]
    ) -> MarkdownFencedCodePaste.Plan? {
        guard !sourceCodeMode, let first = replacements.first, let last = replacements.last else { return nil }
        let blocks: [MarkdownBlock]
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion,
           lastRenderedSnapshot?.syntaxOptions == syntaxOptions {
            let renderedBlocks = lastRenderedReparseBlocks ?? document.blocks
            // An open block's parsed source range excludes its final line
            // ending, but a paste at EOF is still inside the code body.
            let start = max(0, first.range.location - 2)
            let envelope = NSRange(location: start, length: NSMaxRange(last.range) - start)
            let indices = lastRenderedBlockIndex?.candidateIndices(touching: envelope) ?? renderedBlocks.indices
            var startOfRun = indices.lowerBound
            var endOfRun = indices.upperBound
            while startOfRun > 0, startOfRun < endOfRun, renderedBlocks[startOfRun].kind == .quote,
                  renderedBlocks[startOfRun - 1].kind == .quote { startOfRun -= 1 }
            while endOfRun < renderedBlocks.count, endOfRun > startOfRun, renderedBlocks[endOfRun - 1].kind == .quote,
                  renderedBlocks[endOfRun].kind == .quote { endOfRun += 1 }
            blocks = Array(renderedBlocks[startOfRun..<endOfRun])
        } else {
            let touchesQuotes = replacements.contains { edit in
                let line = source.lineRange(for: NSRange(location: edit.range.location, length: 0))
                return MarkdownBlockquote.markerRun(atLineStart: line.location, in: source).depth > 0
            }
            guard touchesQuotes || MarkdownFencedCodePaste.couldCreateCloser(
                in: source, replacementsInSourceOrder: replacements
            ) else { return nil }
            blocks = renderer.parse(source as String).blocks
        }
        return MarkdownFencedCodePaste.plan(in: source, blocks: blocks, replacementsInSourceOrder: replacements)
    }
}
