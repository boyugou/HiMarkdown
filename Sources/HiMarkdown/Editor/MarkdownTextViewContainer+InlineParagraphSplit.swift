import AppKit

extension MarkdownTextViewContainer {
    func inlineParagraphBreak(in selection: NSRange) -> MarkdownBlockEdit? {
        guard let (document, touching) = inlineSelectionContext(for: selection) else { return nil }
        return MarkdownInlineParagraphSplit.edit(in: document, selection: selection, spans: touching, syntaxOptions: syntaxOptions)
    }

    func inlineSelectionContext(for selection: NSRange) -> (ParsedMarkdown, [MarkdownSpan])? {
        let previousOptions = lastRenderedSnapshot?.syntaxOptions
        let document: ParsedMarkdown
        func touchesEndpoint(_ span: MarkdownSpan) -> Bool {
            let start = span.sourceRange.location
            let end = NSMaxRange(span.sourceRange)
            return (start...end).contains(selection.location) || (start...end).contains(NSMaxRange(selection))
        }
        var touching: [MarkdownSpan]
        if lastRenderedTextVersion == textVersion, previousOptions == syntaxOptions,
           let current = lastRenderedDocument, let primary = lastRenderedSourceOrderedSpans, let index = lastRenderedSpanIndex {
            document = current
            touching = primary[index.candidateIndices(touching: selection)].filter(touchesEndpoint)
            touching.append(contentsOf: (lastRenderedNestedEmphasisSpans ?? []).lazy.filter(touchesEndpoint))
            touching.append(contentsOf: (lastRenderedNestedLinkSpans ?? []).lazy.filter(touchesEndpoint))
        } else {
            // The latest keystroke may have created or moved a delimiter.
            // Resolve the edit window without repainting the old paragraph.
            guard MarkdownInlineBoundaries.mightContainFormatting(in: textView.string as NSString, at: selection) else { return nil }
            let live = resolveCurrentSourceParse(previousOptions: previousOptions).state
            document = live.document
            touching = live.document.spans.filter(touchesEndpoint)
            touching.append(contentsOf: live.nestedEmphasis.lazy.filter(touchesEndpoint))
            touching.append(contentsOf: live.nestedLinks.lazy.filter(touchesEndpoint))
        }
        guard !touching.isEmpty else { return nil }
        return (document, touching)
    }
}
