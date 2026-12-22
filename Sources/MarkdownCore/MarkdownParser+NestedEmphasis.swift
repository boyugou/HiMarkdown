import Foundation

extension MarkdownParser {
    /// Emphasis / strong / strong-emphasis spans with code, math, and other
    /// excluded ranges removed, but WITHOUT the containment dedup that
    /// `parseSpans` applies. Used by the editor renderer's nested-emphasis
    /// trait-merge pass so an emphasis run nested inside a strong run still
    /// contributes its italic trait (the deduped span list used for primary
    /// styling drops the inner run).
    ///
    /// Single-line emphasis / strong / strong-emphasis spans render with the
    /// same color (`labelColor`); merging their font traits never conflicts on
    /// any other attribute, which keeps the editor trait-merge pass safe. The
    /// multi-line spans appended here additionally carry `.strikethrough`: a
    /// cross-line `~~…~~` is never produced by the single-line pass, so the
    /// merge pass owns its full styling (foreground + strike attribute) without
    /// colliding with primary styling.
    public func nestedEmphasisSpans(_ source: String, blocks: [MarkdownBlock]) -> [MarkdownSpan] {
        let opaque = emphasisOpaqueSpans(source, blocks: blocks)
        let emphasis = emphasisFamilySpans(source, excluding: opaque.map(\.sourceRange))
        return nestedEmphasisSpans(
            source,
            blocks: blocks,
            emphasis: emphasis,
            opaque: opaque,
            excluded: MarkdownRangeOverlapIndex(Self.inlineExclusions(in: blocks))
        )
    }

    func nestedEmphasisSpans(
        _ source: String,
        blocks: [MarkdownBlock],
        emphasis: [MarkdownSpan],
        opaque: [MarkdownSpan],
        excluded: MarkdownRangeOverlapIndex
    ) -> [MarkdownSpan] {
        var spans = emphasis.filter { span in
            switch span.kind {
            case .strong, .emphasis, .strongEmphasis:
                return !excluded.intersects(span.sourceRange)
            default:
                return false  // single-line strikethrough has its own color/attribute; exclude
            }
        }
        spans.append(contentsOf: multiLineEmphasisSpans(source, blocks: blocks).filter {
            !excluded.intersects($0.sourceRange)
        })
        // Inline code spans bind tighter than emphasis (CommonMark), but the block
        // `excludedRanges` above only cover fenced/indented code. An emphasis run
        // whose delimiters fall inside an INLINE `` `…` `` must be dropped here too,
        // exactly as the primary parse does — otherwise this trait-merge pass
        // re-applies the italic the primary parse already dropped, italicizing the
        // run and concealing its `*`/`_` inside the code span. (Emphasis that fully
        // contains a code span, `` **a `b` c** ``, is kept.)
        guard !opaque.isEmpty else { return spans }
        return removingEmphasisOverlappingMathSpans(removingSpansOverlappingCode(spans + opaque)).filter { span in
            switch span.kind {
            case .strong, .emphasis, .strongEmphasis, .strikethrough: return true
            default: return false
            }
        }
    }

    /// Inline link, wikilink, and hashtag spans (undeduped), excluded-range filtered.
    /// Used by the editor renderer to restyle a link-like span that was dropped
    /// by containment dedup because it sits inside a larger emphasis/strong span
    /// (`**[a](u)**`, `**[[page]]**`, `**#tag**`), so its accent color,
    /// underline where applicable, and markup concealment are still applied.
    public func nestedLinkSpans(_ source: String, blocks: [MarkdownBlock]) -> [MarkdownSpan] {
        nestedLinkSpans(source, blocks: blocks, resolvingReferencesWith: nil)
    }

    func nestedLinkSpans(
        _ source: String, blocks: [MarkdownBlock], resolvingReferencesWith documentDefinitions: ReferenceDefinitions?
    ) -> [MarkdownSpan] {
        let hasBracket = (source as NSString).rangeOfCharacter(from: Self.openBracketCharacterSet)
            .location != NSNotFound
        let localDefinitions = hasBracket && blocks.contains(where: { $0.kind == .referenceDefinition })
            ? parseReferenceDefinitions(source, blocks: blocks)
            : ReferenceDefinitions()
        let definitions = documentDefinitions ?? localDefinitions
        var spans: [MarkdownSpan] = []
        if hasBracket {
            spans = parseLinks(source)
            spans.append(contentsOf: parseReferenceLinks(
                source,
                definitions: definitions.destinationsByLabel,
                titles: definitions.titlesByLabel
            ))
            spans.append(contentsOf: parseWikilinks(source))
        }
        spans.append(contentsOf: parseHashtags(source))
        if hasBracket {
            spans.append(contentsOf: multiLineInlineSpans(source, blocks: blocks).filter(Self.isLinkSpan))
        }
        guard !spans.isEmpty else { return [] }
        let code = parseCodeSpans(
            source,
            structuralExclusions: Self.structuralCodeExclusions(in: blocks),
            blockBoundaries: blocks.map(\.sourceRange)
        )
        return nestedLinkSpans(
            spans,
            opaque: code,
            excluded: MarkdownRangeOverlapIndex(
                Self.inlineExclusions(in: blocks) + localDefinitions
                    .sourceRanges
            )
        )
    }

    static func isLinkSpan(_ span: MarkdownSpan) -> Bool {
        if case .link = span.kind { return true }
        return false
    }

    func nestedLinkSpans(
        _ spans: [MarkdownSpan],
        opaque: [MarkdownSpan],
        excluded: MarkdownRangeOverlapIndex
    ) -> [MarkdownSpan] {
        let included = spans.filter { !excluded.intersects($0.sourceRange) }
        guard !included.isEmpty, !opaque.isEmpty else { return included }
        return removingLinkFamilyOverlappingCodeSpans(included, codeSpans: opaque)
    }

    static func inlineExclusions(in blocks: [MarkdownBlock]) -> [NSRange] {
        blocks.flatMap { block -> [NSRange] in
            switch block.kind {
            case .footnoteDefinition:
                return block.markupRange.map { [$0] } ?? []
            case .fencedCodeBlock, .mathBlock, .indentedCodeBlock, .frontMatter,
                 .htmlComment, .htmlBlock, .tableSeparatorRow, .tableOfContents:
                return [block.sourceRange]
            default:
                return block.quotedCodeRanges
            }
        }
    }

    /// Drops link / wikilink / hashtag spans that intersect an inline code span
    /// without fully containing it, so the code span wins (CommonMark). Mirrors
    /// `removingSpansOverlappingCode` for the link family.
    private func removingLinkFamilyOverlappingCodeSpans(
        _ spans: [MarkdownSpan],
        codeSpans: [MarkdownSpan]
    ) -> [MarkdownSpan] {
        let codeRanges = codeSpans.compactMap { span -> NSRange? in
            if case .code = span.kind { return span.sourceRange }
            return nil
        }
        return filteringOverlaps(in: spans, tighter: codeRanges, keepInterior: false, checks: { _ in true })
    }
}
