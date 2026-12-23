import Foundation

extension MarkdownParser {
    /// Inline editors can inspect a formatted span's label without losing
    /// references whose definitions live elsewhere in the document.
    package func parseInlineSpans(_ text: String, resolvingReferencesIn document: ParsedMarkdown) -> [MarkdownSpan] {
        let definitions = (text as NSString).rangeOfCharacter(from: Self.openBracketCharacterSet).location == NSNotFound
            ? nil
            : parseReferenceDefinitions(document.source, blocks: document.blocks)
        return parseSpans(text, blocks: [], resolvingReferencesWith: definitions)
    }

    private static let starCharacterSet = CharacterSet(charactersIn: "*")
    private static let underscoreCharacterSet = CharacterSet(charactersIn: "_")
    private static let tildeCharacterSet = CharacterSet(charactersIn: "~")
    static let backslashCharacterSet = CharacterSet(charactersIn: "\\")
    private static let angleBracketCharacterSet = CharacterSet(charactersIn: "<")
    static let openBracketCharacterSet = CharacterSet(charactersIn: "[")

    /// - Parameter resolvingReferencesWith: definitions to resolve reference
    ///   links/images against instead of the ones found in `source`. The
    ///   incremental path parses spans for a slice in isolation, but reference
    ///   resolution is document-global — a `[text][label]` in the slice must
    ///   resolve against a `[label]: url` line that may live outside it, so the
    ///   caller passes the whole document's definitions. Exclusion zones still
    ///   come from `source`'s own definition lines (they are slice-local
    ///   ranges). `nil` resolves against `source`'s own definitions.
    func parseSpans(
        _ source: String,
        blocks: [MarkdownBlock],
        resolvingReferencesWith documentDefinitions: ReferenceDefinitions? = nil
    ) -> [MarkdownSpan] {
        scanInlineContent(source, blocks: blocks, documentDefinitions: documentDefinitions, includeNested: false)
            .primary
    }

    /// The full editor parse needs both primary spans and the inner constructs
    /// hidden by containment deduplication. Keep their candidates from the same
    /// scan, before applying each presentation's exclusion rules.
    func scanInlineContent(
        _ source: String, blocks: [MarkdownBlock], documentDefinitions: ReferenceDefinitions? = nil, includeNested: Bool
    ) -> (primary: [MarkdownSpan], nestedEmphasis: [MarkdownSpan], nestedLinks: [MarkdownSpan]) {
        let referenceDefinitions = parseReferenceDefinitions(source, blocks: blocks)
        let resolutionDefinitions = documentDefinitions ?? referenceDefinitions
        let excludedRanges = Self.inlineExclusions(in: blocks)

        // Links, images, reference links/images, wikilinks, and footnote
        // references all require a `[`; one scan lets a bracket-free document
        // (common for plain prose) skip every one of those full-source passes.
        // Skipping never changes output — no `[` means none of them can match.
        let hasOpenBracket = (source as NSString).rangeOfCharacter(from: Self.openBracketCharacterSet)
            .location != NSNotFound

        let opaqueSpans = emphasisOpaqueSpans(source, blocks: blocks)
        let emphasis = emphasisFamilySpans(source, excluding: opaqueSpans.map(\.sourceRange))
        var spans = opaqueSpans
        spans.append(contentsOf: emphasis)
        if syntaxOptions.highlight {
            // One `=` in the text is not a marker: `==x = 1==`.
            spans.append(contentsOf: parseDelimitedSpans(
                source,
                pattern: #"==(?![=\s])((?:(?!==)[^\n])+)(?<=\S)==(?!=)"#,
                kind: .highlight,
                openingLength: 2,
                closingLength: 2
            ))
        }
        if syntaxOptions.subscriptText {
            spans.append(contentsOf: parseSubscriptSpans(source))
        }
        if syntaxOptions.superscript {
            let scanSource = syntaxOptions.footnotes && hasOpenBracket
                ? sourceReservingFootnoteCarets(source)
                : source
            spans.append(contentsOf: parseSuperscriptSpans(scanSource))
        }
        // All four inline-HTML passes require a `<`; one scan lets a document
        // without any angle bracket skip all of them (each is a full-source
        // regex). Skipping never changes output — no `<` means no HTML span.
        if (source as NSString).rangeOfCharacter(from: Self.angleBracketCharacterSet).location != NSNotFound {
            spans.append(contentsOf: parseHTMLUnderlineSpans(source))
            spans.append(contentsOf: parseHTMLRubySpans(source))
            spans.append(contentsOf: parseHTMLInlineTagSpans(source))
            spans.append(contentsOf: parseInlineHTMLBreaks(source))
        }
        if syntaxOptions.footnotes, hasOpenBracket {
            spans.append(contentsOf: parseFootnoteReferences(source))
        }
        spans.append(contentsOf: parseHardLineBreaks(source, blocks: blocks))
        spans.append(contentsOf: parseEscapes(source))
        let wikilinks = hasOpenBracket ? parseWikilinks(source) : []
        let hashtags = parseHashtags(source)
        spans.append(contentsOf: wikilinks)
        spans.append(contentsOf: hashtags)
        spans.append(contentsOf: parseEmojiShortcodes(source))
        if hasOpenBracket {
            spans.append(contentsOf: parseImages(source))
            spans.append(contentsOf: parseReferenceImages(
                source,
                definitions: resolutionDefinitions.destinationsByLabel,
                titles: resolutionDefinitions.titlesByLabel
            ))
        }
        let links = hasOpenBracket ? parseLinks(source) : []
        let referenceLinks = hasOpenBracket
            ? parseReferenceLinks(
                source,
                definitions: resolutionDefinitions.destinationsByLabel,
                titles: resolutionDefinitions.titlesByLabel
            )
            : []
        spans.append(contentsOf: links)
        spans.append(contentsOf: referenceLinks)
        // Links, images, and inline math whose delimiters straddle a soft line
        // break within one paragraph or blockquote. The scanners above stop at
        // the first `\n`, so these are recovered by rerunning them over a joined
        // logical buffer (see `multiLineInlineSpans`). Containment dedup below
        // drops any that coincide with a single-line match.
        let multiLineSpans = multiLineInlineSpans(source, blocks: blocks)
        spans.append(contentsOf: multiLineSpans)
        let bracketed = spans.filter { span in
            switch span.kind {
            case .link, .image, .wikilink: return true
            default: return false
            }
        }
        let autolinks = autolinks(in: source, outside: bracketed)
        spans.append(contentsOf: autolinks)
        let excludedLinks = MarkdownRangeOverlapIndex(excludedRanges + referenceDefinitions.sourceRanges)
        // Every link here, also one inside emphasis, keeps its address literal.
        let addresses = nestedLinkSpans(bracketed + autolinks, opaque: opaqueSpans, excluded: excludedLinks)
        let nsSource = source as NSString
        let primary = filteredSpans(spans, addresses: addresses, excluding: excludedLinks, in: nsSource)
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
        guard includeNested else { return (primary, [], []) }
        // Nested emphasis only excludes block ranges. Reuse the index when they coincide.
        let excluded = referenceDefinitions.sourceRanges.isEmpty
            ? excludedLinks
            : MarkdownRangeOverlapIndex(excludedRanges)
        let nestedEmphasis = nestedEmphasisSpans(
            source, blocks: blocks, emphasis: emphasis, opaque: opaqueSpans, excluded: excluded
        )
        return (
            primary,
            removingSpansCrossingLinks(nestedEmphasis, links: addresses, in: nsSource),
            nestedLinkSpans(
                links + referenceLinks + wikilinks + hashtags + multiLineSpans.filter(Self.isLinkSpan) + autolinks,
                opaque: opaqueSpans,
                excluded: excludedLinks
            )
        )
    }

    private func filteredSpans(
        _ spans: [MarkdownSpan],
        addresses: [MarkdownSpan],
        excluding excludedIndex: MarkdownRangeOverlapIndex,
        in source: NSString
    ) -> [MarkdownSpan] {
        let allowed = spans.filter { !excludedIndex.intersects($0.sourceRange) }
        let outer = removingSpansContainedInLargerSpan(allowed)
        let outsideCode = removingSpansOverlappingCode(outer)
        let outsideMath = removingEmphasisOverlappingMathSpans(outsideCode)
        return removingSpansCrossingLinks(outsideMath, links: addresses, in: source)
    }

    /// Removes spans fully contained within a strictly larger span using a
    /// location-ordered sweep (O(n log n)) instead of the previous O(n^2)
    /// pairwise scan. A span is dropped when some other span with a strictly
    /// greater length fully covers it. Two spans sharing the exact same range
    /// (different kinds) never remove each other.
    ///
    /// Code spans and inline math are leaf constructs that bind tighter than
    /// emphasis (per CommonMark) and have no nested-reapplication channel the way
    /// emphasis (`nestedEmphasisSpans`) and links (`nestedLinkSpans`) do. Dropping
    /// one for being inside a `**…**` would lose the code/math entirely — the
    /// `` `code` `` in `` **a `code`** `` would render as plain bold text. They are
    /// therefore exempt from containment removal so they always survive to style.
    private func removingSpansContainedInLargerSpan(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        guard spans.count > 1 else { return spans }

        let ordered = spans.enumerated().sorted { lhs, rhs in
            let l = lhs.element.sourceRange
            let r = rhs.element.sourceRange
            if l.location != r.location { return l.location < r.location }
            // Same start: process the longer span first so it can contain
            // shorter same-start spans.
            return (l.location + l.length) > (r.location + r.length)
        }

        var removedOriginalIndices = Set<Int>()
        var maxEndBeforeCurrentLocationGroup = Int.min
        var currentGroupLocation = Int.min
        var currentGroupMaxEnd = Int.min

        for entry in ordered {
            let range = entry.element.sourceRange
            let end = range.location + range.length

            if range.location != currentGroupLocation {
                maxEndBeforeCurrentLocationGroup = max(maxEndBeforeCurrentLocationGroup, currentGroupMaxEnd)
                currentGroupLocation = range.location
                currentGroupMaxEnd = Int.min
            }

            // Contained iff a strictly-earlier-starting span reaches past this
            // span's end, or an equal-start span is strictly longer.
            let containedByEarlierStart = maxEndBeforeCurrentLocationGroup >= end
            let containedBySameStartLonger = currentGroupMaxEnd > end
            if containedByEarlierStart || containedBySameStartLonger, !entry.element.kind.bindsTighterThanEmphasis {
                removedOriginalIndices.insert(entry.offset)
            }

            currentGroupMaxEnd = max(currentGroupMaxEnd, end)
        }

        guard !removedOriginalIndices.isEmpty else { return spans }
        return spans.enumerated()
            .filter { !removedOriginalIndices.contains($0.offset) }
            .map(\.element)
    }

    /// The emphasis-family span passes (strong, emphasis, strong-emphasis,
    /// strikethrough), in one place
    /// so `parseSpans` and the editor's nested-emphasis merge pass stay in
    /// sync. Not yet excluded-range-filtered or deduped.
    func emphasisFamilySpans(_ source: String, excluding opaqueRanges: [NSRange]? = nil) -> [MarkdownSpan] {
        // Every pattern below keys on `*`, `_`, or `~`. Detect which of the
        // three are present in one scan and skip the passes whose marker is
        // absent — each pass would otherwise scan the whole source (costly on a
        // large prose document that uses only `*`, or an inert base64 run). The
        // skips never change output: a pass for an absent marker matches nothing.
        let nsSource = source as NSString
        let fullRange = NSRange(location: 0, length: nsSource.length)
        let hasStar = nsSource.rangeOfCharacter(from: Self.starCharacterSet, range: fullRange).location != NSNotFound
        let hasUnderscore = nsSource.rangeOfCharacter(from: Self.underscoreCharacterSet, range: fullRange)
            .location != NSNotFound
        let hasTilde = nsSource.rangeOfCharacter(from: Self.tildeCharacterSet, range: fullRange).location != NSNotFound
        guard hasStar || hasUnderscore || hasTilde else { return [] }

        var spans: [MarkdownSpan] = []
        if hasStar || hasUnderscore {
            let exclusions = opaqueRanges ?? emphasisOpaqueSpans(source).map(\.sourceRange)
            spans.append(contentsOf: parseEmphasisDelimiterRuns(source, excluding: exclusions))
        }
        if hasTilde {
            // One `~` in the text is not a marker: `~~5~6 days~~`.
            spans.append(contentsOf: parseDelimitedSpans(
                source,
                pattern: #"~~(?![~\s])((?:(?!~~)[^\n])+)(?<=\S)~~"#,
                kind: .strikethrough,
                openingLength: 2,
                closingLength: 2
            ))
        }
        return spans
    }

    /// Leaf constructs must be recognized before emphasis pairs delimiters;
    /// filtering afterward cannot recover an opener consumed inside code/math.
    func emphasisOpaqueSpans(_ source: String, blocks: [MarkdownBlock]? = nil) -> [MarkdownSpan] {
        var spans = parseCodeSpans(
            source,
            structuralExclusions: blocks.map { Self.structuralCodeExclusions(in: $0) },
            blockBoundaries: blocks?.map(\.sourceRange)
        )
        if syntaxOptions.inlineMath { spans.append(contentsOf: parseInlineMath(source)) }
        if syntaxOptions.latexMathDelimiters { spans.append(contentsOf: parseLaTeXInlineMath(source)) }
        return spans
    }

    private func parseDelimitedSpans(
        _ source: String,
        pattern: String,
        kind: MarkdownSpan.Kind,
        openingLength: Int,
        closingLength: Int
    ) -> [MarkdownSpan] {
        guard let regex = MarkdownRegexCache.regex(pattern) else { return [] }
        let ns = source as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.matches(in: source, range: range).map { match in
            let contentRange = match.range(at: 1)
            return MarkdownSpan(
                kind: kind,
                sourceRange: match.range,
                openingMarkupRange: NSRange(location: match.range.location, length: openingLength),
                contentRange: contentRange,
                closingMarkupRange: NSRange(
                    location: match.range.location + match.range.length - closingLength,
                    length: closingLength
                )
            )
        }.filterUnescapedOpeningMarkup(in: ns, parser: self)
    }

    func parseSubscriptSpans(_ source: String) -> [MarkdownSpan] {
        parseDelimitedSpans(
            source,
            pattern: #"(?<!~)~([^~\s\n]+)~(?!~)"#,
            kind: .subscriptText,
            openingLength: 1,
            closingLength: 1
        )
    }

    func parseSuperscriptSpans(_ source: String) -> [MarkdownSpan] {
        parseDelimitedSpans(
            source,
            pattern: #"\^([^\^\s\n]+)\^"#,
            kind: .superscriptText,
            openingLength: 1,
            closingLength: 1
        )
    }

    // `parseHTMLUnderlineSpans` and `parseHTMLInlineTagSpans` live in
    // `MarkdownParser+InlineHTML.swift`; `parseInlineMath` in
    // `MarkdownParser+InlineMath.swift`.
}

extension Array where Element == MarkdownSpan {
    // Takes an already-bridged `NSString` — every caller already has one in
    // scope from its own regex-matching setup, so this avoids re-bridging
    // the same source string once per span in the filter below.
    func filterUnescapedOpeningMarkup(in source: NSString, parser: MarkdownParser) -> [MarkdownSpan] {
        filter { span in
            !parser.isEscaped(location: span.openingMarkupRange.location, in: source)
        }
    }
}
