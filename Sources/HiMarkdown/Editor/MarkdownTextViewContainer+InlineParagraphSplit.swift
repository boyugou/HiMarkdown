import AppKit

extension MarkdownTextViewContainer {
    func inlineParagraphBreak(in selection: NSRange) -> MarkdownBlockEdit? {
        let previousOptions = lastRenderedSnapshot?.syntaxOptions
        let document: ParsedMarkdown
        func touchesBreak(_ span: MarkdownSpan) -> Bool {
            span.sourceRange.location <= NSMaxRange(selection) && selection.location <= NSMaxRange(span.sourceRange)
        }
        var touching: [MarkdownSpan]
        if lastRenderedTextVersion == textVersion, previousOptions == syntaxOptions,
           let current = lastRenderedDocument, let primary = lastRenderedSourceOrderedSpans, let index = lastRenderedSpanIndex {
            document = current
            touching = primary[index.candidateIndices(touching: selection)].filter(touchesBreak)
            touching.append(contentsOf: (lastRenderedNestedEmphasisSpans ?? []).lazy.filter(touchesBreak))
            touching.append(contentsOf: (lastRenderedNestedLinkSpans ?? []).lazy.filter(touchesBreak))
        } else {
            // The latest keystroke may have created or moved a delimiter.
            // Resolve the edit window without repainting the old paragraph.
            guard MarkdownInlineParagraphSplit.mightContainFormatting(in: textView.string as NSString, at: selection) else { return nil }
            let live = resolveCurrentSourceParse(previousOptions: previousOptions).state
            document = live.document
            touching = live.document.spans.filter(touchesBreak)
            touching.append(contentsOf: live.nestedEmphasis.lazy.filter(touchesBreak))
            touching.append(contentsOf: live.nestedLinks.lazy.filter(touchesBreak))
        }
        guard !touching.isEmpty else { return nil }
        return MarkdownInlineParagraphSplit.edit(in: document, selection: selection, spans: touching, syntaxOptions: syntaxOptions)
    }
}
