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
              safeRange.length + 32 < newLength else {
            return false
        }
        let oldSliceUpperBound = safeRange.upperBound - (newLength - priorLength)
        return oldSliceUpperBound >= safeRange.location && oldSliceUpperBound <= priorLength
    }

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
        let nsSource = source as NSString
        let newLength = nsSource.length
        let priorLength = (prior.source as NSString).length
        let lengthDelta = newLength - priorLength

        guard canSpliceIncrementally(priorLength: priorLength, newLength: newLength, safeRange: safeRange) else {
            return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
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
                return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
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
            return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
        }

        let slice = nsSource.substring(with: safeRange)
        let sliceBlocks = parseBlocks(slice).map { shift($0, by: safeRange.location) }

        // Code-span pairing is DOCUMENT-GLOBAL (runs pair in sequence from
        // the top, including runs inside fence/math content), so a splice is
        // only sound when the slice leaves that global sequence undisturbed.
        // Two slice-local changes can disturb it: the slice's backtick RUN
        // SEQUENCE changed (a tick typed/deleted/split), or a code-carrying
        // BLOCK KIND changed (an indented/fenced/math block forming or
        // dissolving re-segments the scan). Either, combined with any tick
        // outside the slice, falls back to a full parse. Ordinary typing —
        // even inside code spans — changes neither and stays spliced.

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

        // Reference/footnote definitions resolve usages DOCUMENT-WIDE, and
        // the planner's definition-line guard only sees definitions the
        // prior model knew about. A definition can EMERGE from a dissolving
        // container (a comment that swallowed `[rd]: …` is destroyed) or
        // vanish into a forming one; either way, usages outside the window
        // must re-resolve.
        func definitionCount(_ blocks: [MarkdownBlock], within range: NSRange) -> Int {
            blocks.reduce(0) { count, block in
                guard NSIntersectionRange(block.sourceRange, range).length > 0
                    || NSLocationInRange(block.sourceRange.location, range) else { return count }
                switch block.kind {
                case .referenceDefinition, .footnoteDefinition:
                    return count + 1
                default:
                    return count
                }
            }
        }
        let oldWindowForDefs = NSRange(
            location: min(safeRange.location, priorLength),
            length: max(0, min(oldSliceUpperBound, priorLength) - min(safeRange.location, priorLength))
        )
        if definitionCount(sliceBlocks, within: safeRange) != definitionCount(prior.blocks, within: oldWindowForDefs) {
            return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
        }

        // An UNTERMINATED absorbing block that runs exactly to the slice
        // end parses with EOF geometry inside the slice (no trailing
        // newline) but mid-document geometry in a full parse (newline
        // included) — a one-character splice drift. Only unterminated
        // blocks differ; a closed fence's geometry is boundary-independent.
        if NSMaxRange(safeRange) < nsSource.length {
            for block in sliceBlocks {
                guard NSMaxRange(block.sourceRange) >= NSMaxRange(safeRange) - 1 else { continue }
                let isAbsorbing: Bool
                let closerShape: (String) -> Bool
                switch block.kind {
                case .fencedCodeBlock:
                    isAbsorbing = true
                    // Only a run of the opener's own marker character, at least as long, closes
                    // the block: a `~~~` line inside a backtick fence is content.
                    let openerLine = nsSource
                        .substring(with: nsSource.lineRange(for: NSRange(
                            location: min(block.sourceRange.location, nsSource.length),
                            length: 0
                        )))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let marker = openerLine.first.map { $0 == "~" ? Character("~") : Character("`") } ?? "`"
                    let openerRun = openerLine.prefix { $0 == marker }.count
                    closerShape = { line in
                        let run = line.prefix { $0 == marker }.count
                        return run >= max(3, openerRun) && line.dropFirst(run).allSatisfy { $0 == " " || $0 == "\t" }
                    }
                case .mathBlock:
                    isAbsorbing = true
                    closerShape = { $0 == "$$" }
                case .htmlComment:
                    isAbsorbing = true
                    closerShape = { $0.contains("-->") }
                default:
                    isAbsorbing = false
                    closerShape = { _ in true }
                }
                guard isAbsorbing else { continue }
                // A block range stops before its last line's terminator, so the end
                // offset sits ON that line even when the line is empty (probing the
                // last character would land on the previous line's terminator).
                let lastProbe = min(NSMaxRange(block.sourceRange), nsSource.length)
                var lastLine = nsSource.substring(with: nsSource.lineRange(for: NSRange(
                    location: lastProbe,
                    length: 0
                )))
                while lastLine.hasSuffix("\n") || lastLine.hasSuffix("\r") { lastLine.removeLast() }
                let isMultiLine = block.sourceRange.length > lastLine.count + 1
                if isMultiLine, !closerShape(lastLine.trimmingCharacters(in: .whitespaces)) {
                    return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
                }
            }
        }

        if slicePairingMayCouple(
            nsSource: nsSource, safeRange: safeRange, prior: prior,
            oldSliceUpperBound: oldSliceUpperBound,
            sliceBlocks: sliceBlocks, sliceSpans: sliceSpans
        ) {
            return IncrementalParseResult(document: parse(source), reparsedSliceBlocks: nil)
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

    /// Whether slice-local backtick pairing can diverge from full-parse
    /// pairing: the slice contains a backtick AND the prefix carries an
    /// unpaired one (a backtick outside every prior code-span range), or
    /// the suffix contains any backtick (a slice-local leftover could pair
    /// across the upper boundary in the full parse).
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

    private func slicePairingMayCouple(
        nsSource: NSString,
        safeRange: NSRange,
        prior: ParsedMarkdown,
        oldSliceUpperBound: Int,
        sliceBlocks: [MarkdownBlock],
        sliceSpans: [MarkdownSpan]
    ) -> Bool {
        let tick = "`"
        let priorNS = prior.source as NSString
        let sliceHasTick = nsSource.range(of: tick, options: .literal, range: safeRange).location != NSNotFound
        let suffixStart = max(0, min(oldSliceUpperBound, priorNS.length))
        // Backtick runs inside fenced code, math, front matter, comments, and indented
        // code are consumed by block parsing and never pair inline, so they cannot
        // couple an edit with the rest of the document. Needed only when the slice has a tick.
        lazy var structuralPrior = Self.structuralCodeExclusions(in: prior.blocks).sorted { $0.location < $1.location }

        // A: the slice re-pairs its own ticks in isolation; an UNPAIRED tick
        // before the slice means the full parse pairs them differently.
        if sliceHasTick, safeRange.location > 0 {
            let prefixEnd = min(safeRange.location, priorNS.length)
            // Spans are location-sorted, so the code spans before the slice are a prefix of them.
            let spansBeforeSlice = prior.spans.prefix(Self.firstSpanIndex(atOrAfter: prefixEnd, in: prior.spans))
            let codeRanges = (codeSpanRanges(spansBeforeSlice) + structuralPrior).sorted { $0.location < $1.location }
            if hasUnpairedTick(in: priorNS, range: NSRange(location: 0, length: prefixEnd), codeRanges: codeRanges) {
                return true
            }
        }

        // B: a slice tick the slice respan left UNPAIRED would pair forward
        // into the suffix in the full parse.
        if sliceHasTick {
            let sliceCodeRanges = (codeSpanRanges(sliceSpans) + Self.structuralCodeExclusions(in: sliceBlocks))
                .sorted { $0.location < $1.location }
            if hasUnpairedTick(in: nsSource, range: safeRange, codeRanges: sliceCodeRanges),
               suffixStart < priorNS.length,
               hasUnpairedTick(
                   in: priorNS,
                   range: NSRange(location: suffixStart, length: priorNS.length - suffixStart),
                   codeRanges: structuralPrior
               ) {
                return true
            }
        }

        // C: ANY block-kind change in the slice re-segments cross-line span
        // pairing — excluded containers gate the scan directly, and every
        // other kind change moves a paragraph-RUN boundary (a heading
        // dissolving into a paragraph lets `$`/`*` runs pair through it).
        // Ordinary typing preserves kinds, so only structural keystrokes
        // pay, and only when a pairing delimiter exists outside the slice.
        let oldSliceRange = NSRange(
            location: min(safeRange.location, priorNS.length),
            length: max(0, min(oldSliceUpperBound, priorNS.length) - min(safeRange.location, priorNS.length))
        )
        func kinds(_ blocks: [MarkdownBlock], within range: NSRange) -> [String] {
            blocks.compactMap { block in
                guard NSIntersectionRange(block.sourceRange, range).length > 0
                    || NSLocationInRange(block.sourceRange.location, range) else { return nil }
                return "\(block.kind)"
            }.sorted()
        }
        if kinds(sliceBlocks, within: safeRange) != kinds(prior.blocks, within: oldSliceRange) {
            func hasPairingDelimiter(_ ns: NSString, _ range: NSRange) -> Bool {
                guard range.length > 0 else { return false }
                for needle in ["`", "~~~", "$", "*", "_", "[", "]"] {
                    if ns.range(of: needle, options: [], range: range).location != NSNotFound { return true }
                }
                return false
            }
            let prefixRange = NSRange(location: 0, length: min(safeRange.location, priorNS.length))
            let suffixRange = NSRange(
                location: max(0, min(oldSliceUpperBound, priorNS.length)),
                length: max(0, priorNS.length - max(0, min(oldSliceUpperBound, priorNS.length)))
            )
            if hasPairingDelimiter(priorNS, prefixRange) || hasPairingDelimiter(priorNS, suffixRange) {
                return true
            }
        }
        return false
    }

    /// The source ranges of the `.code` spans in `spans`, preserving order.
    /// `spans` are location-sorted, so the result is too — the contract
    /// `hasUnpairedTick` relies on.
    private func codeSpanRanges<Spans: Sequence<MarkdownSpan>>(_ spans: Spans) -> [NSRange] {
        spans.compactMap { span in
            if case .code = span.kind { return span.sourceRange } else { return nil }
        }
    }

    /// The index of the first span starting at or after `location` in location-sorted `spans`.
    private static func firstSpanIndex(atOrAfter location: Int, in spans: [MarkdownSpan]) -> Int {
        var low = 0
        var high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].sourceRange.location < location { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Whether `range` of `ns` contains a backtick that falls OUTSIDE every code range — an
    /// unpaired tick the slice respan can't account for. `codeRanges` is sorted ascending by
    /// location, so one forward cursor walks the stretches between code ranges, and each stretch
    /// is scanned through a UTF-16 buffer: a search call per tick costs several times more than
    /// the comparison it stands for, which adds up over a long prefix.
    private func hasUnpairedTick(in ns: NSString, range: NSRange, codeRanges: [NSRange]) -> Bool {
        let end = NSMaxRange(range)
        var position = range.location
        var codeIndex = 0
        var buffer = [unichar](repeating: 0, count: 4096)
        while position < end {
            while codeIndex < codeRanges.count, NSMaxRange(codeRanges[codeIndex]) <= position { codeIndex += 1 }
            var stretchEnd = end
            if codeIndex < codeRanges.count {
                let code = codeRanges[codeIndex]
                if code.location <= position {
                    position = NSMaxRange(code)
                    continue
                }
                stretchEnd = min(end, code.location)
            }
            while position < stretchEnd {
                let count = min(buffer.count, stretchEnd - position)
                ns.getCharacters(&buffer, range: NSRange(location: position, length: count))
                if buffer.prefix(count).contains(0x60) { return true }
                position += count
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
    /// `parseIncremental` and the matching `slice` + `sliceBlocks`.
    /// Whether the prefix-reuse splice is sound for these prior nested
    /// spans: a span STRADDLING either slice boundary belongs to neither
    /// the kept prefix nor the shifted suffix and the slice cannot
    /// re-derive it (its partner delimiter is outside) — callers must run
    /// the full scan instead.
    public static func nestedSpliceIsSound(
        priorSpans: [MarkdownSpan],
        safeRange: NSRange,
        priorLength: Int,
        newLength: Int,
        sliceBlocks: [MarkdownBlock] = [],
        priorBlocks: [MarkdownBlock] = []
    ) -> Bool {
        let oldSliceUpperBound = safeRange.upperBound - (newLength - priorLength)
        for span in priorSpans {
            let straddlesLower = span.sourceRange.location < safeRange.location
                && span.sourceRange.upperBound > safeRange.location
            let straddlesUpper = span.sourceRange.location < oldSliceUpperBound
                && span.sourceRange.upperBound > oldSliceUpperBound
            if straddlesLower || straddlesUpper { return false }
        }
        // A block-kind change re-contextualizes prefix/suffix spans the
        // splice reuses verbatim (a line entering a code fence sheds its
        // hashtags/links): same rule as the main span pipeline.
        if !sliceBlocks.isEmpty || !priorBlocks.isEmpty {
            let oldSliceRange = NSRange(
                location: safeRange.location,
                length: max(0, oldSliceUpperBound - safeRange.location)
            )
            func kinds(_ blocks: [MarkdownBlock], within range: NSRange) -> [String] {
                blocks.compactMap { block in
                    guard NSIntersectionRange(block.sourceRange, range).length > 0
                        || NSLocationInRange(block.sourceRange.location, range) else { return nil }
                    return "\(block.kind)"
                }.sorted()
            }
            if kinds(sliceBlocks, within: safeRange) != kinds(priorBlocks, within: oldSliceRange) {
                return false
            }
        }
        return true
    }

    public func nestedSpansIncremental(
        scan: (String, [MarkdownBlock]) -> [MarkdownSpan],
        slice: String,
        sliceBlocks: [MarkdownBlock],
        safeRange: NSRange,
        priorSpans: [MarkdownSpan],
        priorLength: Int,
        newLength: Int
    ) -> [MarkdownSpan] {
        let lengthDelta = newLength - priorLength
        let oldSliceUpperBound = safeRange.upperBound - lengthDelta
        // Scan only the slice (its blocks are slice-relative for the scan).
        let sliceRelBlocks = sliceBlocks.map { shift($0, by: -safeRange.location) }
        let sliceScanned = scan(slice, sliceRelBlocks).map { shift($0, by: safeRange.location) }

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
