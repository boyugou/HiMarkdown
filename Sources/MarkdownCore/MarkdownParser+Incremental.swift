import Foundation

extension MarkdownParser {
    public struct IncrementalParseResult {
        public let document: ParsedMarkdown
        /// Blocks parsed from the current safe slice, already shifted into
        /// absolute source coordinates. `nil` means the parser fell back to a
        /// full parse and callers must not splice dependent scans.
        public let reparsedSliceBlocks: [MarkdownBlock]?
        let documentDefinitions: ReferenceDefinitions?

        public init(document: ParsedMarkdown, reparsedSliceBlocks: [MarkdownBlock]?) {
            self.init(document: document, reparsedSliceBlocks: reparsedSliceBlocks, documentDefinitions: nil)
        }

        init(
            document: ParsedMarkdown,
            reparsedSliceBlocks: [MarkdownBlock]?,
            documentDefinitions: ReferenceDefinitions?
        ) {
            self.document = document
            self.reparsedSliceBlocks = reparsedSliceBlocks
            self.documentDefinitions = documentDefinitions
        }
    }

    /// Whether an edit can be spliced incrementally rather than re-parsed
    /// whole. The block parse (`parseIncremental`) and the render path's
    /// nested-span splice must agree on this: when it returns `false` the block
    /// parse falls back to a full parse, and the caller must likewise re-scan
    /// nested spans over the whole document rather than splicing prior spans
    /// with position math this very check rejected.
    ///
    /// Returns `false` when the safe slice covers (almost) the whole document
    /// (incremental work isn't worth it) or when mapping the slice's pre-edit
    /// upper bound lands out of the prior source (the length delta is
    /// inconsistent with the slice, e.g. a wildly different prior length).
    public func canSpliceIncrementally(priorLength: Int, newLength: Int, safeRange: NSRange) -> Bool {
        guard safeRange.location >= 0,
              safeRange.upperBound <= newLength,
              Self.isWorthSplicing(safeRange, newLength: newLength) else {
            return false
        }
        let oldSliceUpperBound = safeRange.upperBound - (newLength - priorLength)
        return oldSliceUpperBound >= safeRange.location && oldSliceUpperBound <= priorLength
    }

    /// Whether a slice leaves enough of the document out for a splice to be of use.
    static func isWorthSplicing(_ slice: NSRange, newLength: Int) -> Bool {
        slice.length + 32 < newLength
    }

    /// Re-parses only the region affected by a recent edit, splicing the
    /// result into a prior full parse. The dominant per-keystroke cost on a
    /// 36 KB document was a full parseBlocks call (~74 ms); for a typing-in-
    /// one-paragraph edit only that paragraph actually needs re-parsing, so
    /// limiting the work to the planner-supplied safe slice cuts the cost
    /// roughly to the slice size and brings typing close to the click cost.
    ///
    /// Inputs:
    /// - `source`: the current full document text (after the edit).
    /// - `prior`: the previous full parse (its `source` is the pre-edit text).
    /// - `safeRange`: a range in the current source that the
    ///   `MarkdownReparseWindowPlanner` already expanded to block boundaries.
    ///   Falls back to a full parse when the safe range covers (almost) the
    ///   whole document or when the math of mapping pre/post-edit positions
    ///   doesn't add up (e.g. the prior parse is for a wildly different
    ///   source length).
    public func parseIncremental(
        source: String,
        prior: ParsedMarkdown,
        safeRange: NSRange
    ) -> ParsedMarkdown {
        parseIncrementalWithSliceBlocks(source: source, prior: prior, safeRange: safeRange).document
    }

    public func parseIncrementalWithSliceBlocks(
        source: String,
        prior: ParsedMarkdown,
        safeRange: NSRange
    ) -> IncrementalParseResult {
        splicing(source: source, prior: prior, safeRange: safeRange)
            ?? IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
    }

    /// The prior parse with the slice parsed again and spliced in, or nil when the slice does not
    /// show everything that the edit changed.
    func splicing(source: String, prior: ParsedMarkdown, safeRange: NSRange) -> IncrementalParseResult? {
        let nsSource = source as NSString
        let newLength = nsSource.length
        let priorLength = (prior.source as NSString).length
        let lengthDelta = newLength - priorLength

        guard canSpliceIncrementally(priorLength: priorLength, newLength: newLength, safeRange: safeRange) else {
            return nil
        }

        // The slice's bounds in the PRE-edit source: any block that lived at
        // or after `oldSliceUpperBound` in the prior parse is unchanged and
        // gets shifted by lengthDelta into the new parse.
        let oldSliceUpperBound = safeRange.upperBound - lengthDelta

        // A prior span that STRADDLES a slice boundary (cross-line code
        // spans pair backtick runs across lines; multi-line constructs in
        // general) belongs to neither the kept prefix nor the shifted
        // suffix, and the slice cannot re-derive it — its partner delimiter
        // lives outside the window. Splicing would silently drop it; fall
        // back to a full parse instead. O(spans).
        for span in prior.spans {
            let straddlesLower = span.sourceRange.location < safeRange.location
                && span.sourceRange.upperBound > safeRange.location
            let straddlesUpper = span.sourceRange.location < oldSliceUpperBound
                && span.sourceRange.upperBound > oldSliceUpperBound
            if straddlesLower || straddlesUpper {
                return nil
            }
        }

        // Re-parse the slice in isolation and translate its block ranges into
        // absolute positions. parseBlocks's post-passes (front matter, fenced
        // code, math, html, setext, definition lists, tables, alerts) all
        // operate on the slice's own line index, so the slice must contain
        // complete blocks — that's what the planner guarantees.
        // A terminated math/fence block whose CLOSING line the edit destroys
        // re-opens and absorbs everything below — but a window equal to the
        // old block re-closes it at the window edge, splicing stale suffix
        // blocks. The pre-edit text knows which lines were real closers;
        // compare them against the post-edit text and fall back when one
        // stopped closing. (Openers are separate delimiter blocks already
        // guarded at the planner.)
        if editDestroysEmbeddedCloser(
            nsSource: nsSource,
            prior: prior,
            safeRange: safeRange,
            lengthDelta: lengthDelta
        ) {
            return nil
        }

        guard codeAboveStillEnds(before: safeRange, in: nsSource, prior: prior) else { return nil }

        let slice = nsSource.substring(with: safeRange)
        var context = context(ofSlice: safeRange, in: nsSource, blocks: prior.blocks)
        let sliceBlocks = parseBlocks(slice, startsDocument: safeRange.location == 0, context: &context)
            .map { shift($0, by: safeRange.location) }
        guard handsOnTheSame(
            context, below: NSMaxRange(safeRange), in: nsSource,
            oldSlice: NSRange(location: safeRange.location, length: oldSliceUpperBound - safeRange.location),
            prior: prior
        ) else {
            return nil
        }

        // Prior blocks entirely before the slice are unchanged in content
        // AND position; reuse them as-is. Prior blocks entirely after the
        // slice's pre-edit upper bound are unchanged in content; shift their
        // ranges by the edit's length delta.
        var merged: [MarkdownBlock] = []
        merged.reserveCapacity(prior.blocks.count + sliceBlocks.count)
        for block in prior.blocks {
            // The slice owns its start position, so a zero-length block sitting
            // exactly at `safeRange.location` (e.g. a blank line at a paragraph
            // boundary) is re-parsed by the slice; keeping it here too would
            // duplicate it. Require the prefix block to start strictly before
            // the slice, which excludes only that boundary case.
            if block.sourceRange.upperBound <= safeRange.location,
               block.sourceRange.location < safeRange.location {
                merged.append(block)
            }
        }
        merged.append(contentsOf: sliceBlocks)
        for block in prior.blocks {
            if block.sourceRange.location >= oldSliceUpperBound {
                merged.append(shift(block, by: lengthDelta))
            }
        }

        // Splice spans the same way we spliced blocks: unchanged prefix
        // blocks contribute their prior spans verbatim; unchanged suffix
        // blocks contribute their prior spans shifted by lengthDelta; and
        // the slice's spans are re-parsed against the slice itself and
        // shifted to absolute positions. parseSpans over the full source
        // was running ~30 ms per keystroke on 34 KB docs even after the
        // block parse was sliced — that was the next biggest cost. By
        // mirroring the splicing trick, span work also stays O(slice).
        //
        // Reference links/images resolve against `[label]: url` lines anywhere
        // in the document, so a usage inside the slice needs the document-wide
        // definition map, not just the slice's own. Collected from the merged
        // block model (O(definition lines)); skipped entirely when the document
        // has no definition blocks. Edits ON a definition line force a full
        // reparse at the planner, so usages outside the slice never go stale.
        let documentDefinitions: ReferenceDefinitions? =
            merged.contains(where: { $0.kind == .referenceDefinition })
                ? parseReferenceDefinitions(source, blocks: merged)
                : nil
        let sliceSpans = parseSpans(
            slice,
            blocks: sliceBlocks.map { shift($0, by: -safeRange.location) },
            resolvingReferencesWith: documentDefinitions
        )
        .map { shift($0, by: safeRange.location) }

        // A link reference definition resolves usages anywhere in the document, so the spans outside
        // the slice hold only while the slice defines what it defined before.
        func definitionLines(_ blocks: [MarkdownBlock], in text: NSString, from start: Int, to end: Int) -> [String] {
            blocks.filter {
                $0.kind == .referenceDefinition && $0.sourceRange.location >= start && $0.sourceRange.location < end
            }
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
            .map { text.substring(with: $0.sourceRange) }
        }
        let priorDefinitions = definitionLines(
            prior.blocks, in: prior.source as NSString, from: safeRange.location, to: oldSliceUpperBound
        )
        if definitionLines(sliceBlocks, in: nsSource, from: 0, to: .max) != priorDefinitions {
            return nil
        }

        // An open code or math block takes in everything below it, so it cannot end with the slice.
        if NSMaxRange(safeRange) < newLength, sliceBlocks.contains(where: {
            $0.isOpen(atEndOf: NSMaxRange(safeRange))
        }) {
            return nil
        }

        if followsBackslash(lineAt: safeRange.location, in: nsSource)
            || followsBackslash(lineAt: NSMaxRange(safeRange), in: nsSource) { return nil }
        if !isBoundedByBlankLines(safeRange, sliceBlocks: sliceBlocks, documentLength: newLength),
           changesBlockKinds(sliceBlocks, prior: prior, oldSlice: safeRange.location..<oldSliceUpperBound)
           || inlineRunCrossesSlice(
               nsSource: nsSource, safeRange: safeRange, prior: prior,
               oldSliceUpperBound: oldSliceUpperBound, sliceBlocks: sliceBlocks
           ) {
            return nil
        }

        var spans: [MarkdownSpan] = []
        spans.reserveCapacity(prior.spans.count + sliceSpans.count)
        for span in prior.spans {
            // See the block merge above: exclude a zero-length prefix element at
            // the slice start, which the slice re-emits.
            if span.sourceRange.upperBound <= safeRange.location,
               span.sourceRange.location < safeRange.location {
                spans.append(span)
            }
        }
        spans.append(contentsOf: sliceSpans)
        for span in prior.spans {
            if span.sourceRange.location >= oldSliceUpperBound {
                spans.append(shift(span, by: lengthDelta))
            }
        }
        return IncrementalParseResult(
            document: ParsedMarkdown(source: source, blocks: merged, spans: spans),
            reparsedSliceBlocks: sliceBlocks,
            documentDefinitions: documentDefinitions
        )
    }

    /// Whether the edit took away the line that closed a block, so that the block now reaches
    /// further down than the slice.
    private func editDestroysEmbeddedCloser(
        nsSource: NSString,
        prior: ParsedMarkdown,
        safeRange: NSRange,
        lengthDelta: Int
    ) -> Bool {
        let priorNS = prior.source as NSString
        func trimmed(_ ns: NSString, lineAt location: Int) -> String {
            guard location >= 0, location < ns.length else { return "" }
            var text = ns.substring(with: ns.lineRange(for: NSRange(location: location, length: 0)))
            while text.hasSuffix("\n") || text.hasSuffix("\r") { text.removeLast() }
            return text.trimmingCharacters(in: .whitespaces)
        }
        for block in prior.blocks {
            enum CloserFamily { case math, fence, comment, frontMatter }
            let family: CloserFamily
            switch block.kind {
            case .mathBlock: family = .math
            case .fencedCodeBlock: family = .fence
            case .htmlComment: family = .comment
            case .frontMatter: family = .frontMatter
            default: continue
            }
            let oldRange = block.sourceRange
            let editStart = safeRange.location

            func delimiterDestroyed(probe: Int, wasShape: (String) -> Bool, stillShape: (String) -> Bool) -> Bool {
                guard probe >= 0, probe < priorNS.length else { return false }
                let preLine = priorNS.lineRange(for: NSRange(location: probe, length: 0))
                let mappedLine = NSRange(
                    location: preLine.location >= editStart ? preLine.location + lengthDelta : preLine.location,
                    length: preLine.length
                )
                guard NSIntersectionRange(mappedLine, safeRange).length > 0 else { return false }
                let pre = trimmed(priorNS, lineAt: probe)
                guard wasShape(pre) else { return false }
                let mappedProbe = probe >= editStart ? probe + lengthDelta : probe
                let post = trimmed(nsSource, lineAt: min(max(0, mappedProbe), max(0, nsSource.length - 1)))
                return !stillShape(post)
            }

            // Closer (when anything below exists to go stale).
            if NSMaxRange(oldRange) < priorNS.length {
                let lastProbe = max(oldRange.location, NSMaxRange(oldRange) - 1)
                let closerShape: (String) -> Bool
                switch family {
                case .math: closerShape = { $0 == "$$" }
                case .fence: closerShape = { $0.hasPrefix("```") || $0.hasPrefix("~~~") }
                case .comment: closerShape = { $0.contains("-->") }
                case .frontMatter: closerShape = { $0 == "---" || $0 == "..." || $0 == "+++" }
                }
                if delimiterDestroyed(probe: lastProbe, wasShape: closerShape, stillShape: closerShape) {
                    return true
                }
            }
            // Math OPENER: fences carry a separate delimiter block the
            // planner already guards; math does not, and destroying its
            // opening `$$` releases the whole block's lines AND lets a later
            // `$$` re-open over the suffix.
            if family == .math {
                let openShape: (String) -> Bool = { $0.hasPrefix("$$") }
                if delimiterDestroyed(probe: oldRange.location, wasShape: openShape, stillShape: openShape) {
                    return true
                }
            }
        }
        return false
    }

    /// Splice variant of `nestedEmphasisSpans` / `nestedLinkSpans`. The
    /// renderer needs these scans on every render but they were running
    /// full-doc on every keystroke even after block + span splicing. By
    /// scanning only the slice and reusing prior spans for the unchanged
    /// prefix/suffix, the per-keystroke nested-span cost drops to O(slice).
    /// Pass the same `safeRange` and `priorLength` you'd pass to
    /// `parseIncremental` and the spans that `nestedSpans(inSlice:)` found.
    /// Whether the prefix-reuse splice is sound for these prior nested
    /// spans: a span STRADDLING either slice boundary belongs to neither
    /// the kept prefix nor the shifted suffix and the slice cannot
    /// re-derive it (its partner delimiter is outside) — callers must run
    /// the full scan instead.
    public static func nestedSpliceIsSound(
        priorSpans: [MarkdownSpan],
        safeRange: NSRange,
        priorLength: Int,
        newLength: Int
    ) -> Bool {
        let oldSliceUpperBound = safeRange.upperBound - (newLength - priorLength)
        for span in priorSpans {
            let straddlesLower = span.sourceRange.location < safeRange.location
                && span.sourceRange.upperBound > safeRange.location
            let straddlesUpper = span.sourceRange.location < oldSliceUpperBound
                && span.sourceRange.upperBound > oldSliceUpperBound
            if straddlesLower || straddlesUpper { return false }
        }
        return true
    }

    func nestedSpans(
        inSlice slice: String, sliceBlocks: [MarkdownBlock], at location: Int,
        documentDefinitions: ReferenceDefinitions?
    ) -> (emphasis: [MarkdownSpan], links: [MarkdownSpan]) {
        // The blocks are relative to the slice during the scan.
        let inline = scanInlineContent(
            slice, blocks: sliceBlocks.map { shift($0, by: -location) },
            documentDefinitions: documentDefinitions, includeNested: true
        )
        return (
            inline.nestedEmphasis.map { shift($0, by: location) }, inline.nestedLinks.map { shift($0, by: location) }
        )
    }

    func nestedSpansIncremental(
        scanned sliceScanned: [MarkdownSpan],
        safeRange: NSRange,
        priorSpans: [MarkdownSpan],
        priorLength: Int,
        newLength: Int
    ) -> [MarkdownSpan] {
        let lengthDelta = newLength - priorLength
        let oldSliceUpperBound = safeRange.upperBound - lengthDelta
        var merged: [MarkdownSpan] = []
        merged.reserveCapacity(priorSpans.count + sliceScanned.count)
        for span in priorSpans {
            // See `parseIncrementalWithSliceBlocks`: exclude a zero-length prefix
            // element at the slice start, which the slice re-emits.
            if span.sourceRange.upperBound <= safeRange.location,
               span.sourceRange.location < safeRange.location {
                merged.append(span)
            }
        }
        merged.append(contentsOf: sliceScanned)
        for span in priorSpans {
            if span.sourceRange.location >= oldSliceUpperBound {
                merged.append(shift(span, by: lengthDelta))
            }
        }
        return merged
    }

    private func shift(_ span: MarkdownSpan, by delta: Int) -> MarkdownSpan {
        guard delta != 0 else { return span }
        return MarkdownSpan(
            kind: span.kind,
            sourceRange: shift(span.sourceRange, by: delta),
            openingMarkupRange: shift(span.openingMarkupRange, by: delta),
            contentRange: shift(span.contentRange, by: delta),
            closingMarkupRange: shift(span.closingMarkupRange, by: delta),
            linkDestinationRange: span.linkDestinationRange.map { shift($0, by: delta) }
        )
    }

    /// Translates a MarkdownBlock's NSRanges by `delta`, leaving the
    /// kind and column alignments untouched.
    private func shift(_ block: MarkdownBlock, by delta: Int) -> MarkdownBlock {
        guard delta != 0 else { return block }
        return MarkdownBlock(
            kind: block.kind,
            sourceRange: shift(block.sourceRange, by: delta),
            markupRange: block.markupRange.map { shift($0, by: delta) },
            trailingMarkupRange: block.trailingMarkupRange.map { shift($0, by: delta) },
            contentRange: shift(block.contentRange, by: delta),
            columnAlignments: block.columnAlignments,
            quotedCodeRanges: block.quotedCodeRanges.map { shift($0, by: delta) }
        )
    }

    private func shift(_ range: NSRange, by delta: Int) -> NSRange {
        NSRange(location: range.location + delta, length: range.length)
    }
}
