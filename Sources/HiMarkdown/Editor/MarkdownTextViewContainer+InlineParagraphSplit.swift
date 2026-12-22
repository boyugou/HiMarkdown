import AppKit

extension MarkdownTextViewContainer {
    func inlineParagraphBreak(in selection: NSRange, paragraphSeparator: String? = nil) -> MarkdownBlockEdit? {
        guard let (document, touching) = inlineSelectionContext(for: selection) else { return nil }
        return MarkdownInlineParagraphSplit.edit(
            in: document,
            selection: selection,
            spans: touching,
            syntaxOptions: syntaxOptions,
            paragraphSeparator: paragraphSeparator
        )
    }

    func inlineSelectionContext(
        for selection: NSRange,
        includingCopiedReferences: Bool = false,
        includingInside: Bool = false
    ) -> (ParsedMarkdown, [MarkdownSpan])? {
        let previousOptions = lastRenderedSnapshot?.syntaxOptions
        let document: ParsedMarkdown
        func includesSpan(_ span: MarkdownSpan) -> Bool {
            let start = span.sourceRange.location
            let end = NSMaxRange(span.sourceRange)
            if includingCopiedReferences, case .link = span.kind, span.linkDestinationRange == nil,
               selection.location <= start, end <= NSMaxRange(selection) { return true }
            if includingInside, NSLocationInRange(start, selection) { return true }
            return (start...end).contains(selection.location) || (start...end).contains(NSMaxRange(selection))
        }
        var touching: [MarkdownSpan]
        if lastRenderedTextVersion == textVersion, previousOptions == syntaxOptions,
           let current = lastRenderedDocument, let primary = lastRenderedSourceOrderedSpans,
           let index = lastRenderedSpanIndex {
            document = current
            touching = primary[index.candidateIndices(touching: selection)].filter(includesSpan)
            touching.append(contentsOf: (lastRenderedNestedEmphasisSpans ?? []).lazy.filter(includesSpan))
            touching.append(contentsOf: (lastRenderedNestedLinkSpans ?? []).lazy.filter(includesSpan))
        } else {
            // The latest keystroke may have created or moved a delimiter.
            // Resolve the edit window without repainting the old paragraph.
            guard MarkdownInlineBoundaries.mightContainFormatting(in: textView.string as NSString, at: selection)
            else { return nil }
            let live = resolveCurrentSourceParse(previousOptions: previousOptions).state
            document = live.document
            touching = live.document.spans.filter(includesSpan)
            touching.append(contentsOf: live.nestedEmphasis.lazy.filter(includesSpan))
            touching.append(contentsOf: live.nestedLinks.lazy.filter(includesSpan))
        }
        guard !touching.isEmpty else { return nil }
        return (document, touching)
    }

    /// Link addresses, image sources and other source the formatted document
    /// does not show.
    func hiddenSourceRanges() -> [NSRange] {
        if lastRenderedTextVersion == textVersion, let document = lastRenderedDocument {
            return MarkdownVisibleTextSearch.hiddenRanges(
                in: document,
                nestedSpans: (lastRenderedNestedEmphasisSpans ?? []) + (lastRenderedNestedLinkSpans ?? [])
            )
        }
        let live = resolveCurrentSourceParse(previousOptions: lastRenderedSnapshot?.syntaxOptions).state
        return MarkdownVisibleTextSearch.hiddenRanges(
            in: live.document, nestedSpans: live.nestedEmphasis + live.nestedLinks
        )
    }
}
