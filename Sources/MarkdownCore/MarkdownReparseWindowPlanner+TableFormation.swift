import Foundation

extension MarkdownReparseWindowPlanner {
    /// Whether the edit can FORM (or destroy) a table with lines outside the
    /// touched range — the table analog of setext formation. A separator-
    /// shaped line (`|---|---|`) fuses with pipe-bearing neighbors into a
    /// headed or headerless table, so an edit that makes a line pipe-bearing
    /// next to a separator (or writes/destroys a separator next to
    /// pipe-bearing lines) changes block structure on lines the window never
    /// touches. Lines already inside pre-edit table rows stay windowed — the
    /// existing block-kind widening reparses those tables whole.
    func tableFormationRequiresFullReparse(
        source: String,
        touchedRange: NSRange,
        tableRowRanges: [NSRange]
    ) -> Bool {
        let nsSource = source as NSString
        guard touchedRange.location >= 0, NSMaxRange(touchedRange) <= nsSource.length else {
            return false
        }

        func insideExistingTable(_ range: NSRange) -> Bool {
            tableRowRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }

        func line(at location: Int) -> (range: NSRange, text: String)? {
            guard location >= 0, location < nsSource.length else { return nil }
            let range = nsSource.lineRange(for: NSRange(location: location, length: 0))
            var text = nsSource.substring(with: range)
            // The classifier's predicates take newline-free lines (parser
            // parity); lineRange includes the terminator.
            while text.hasSuffix("\n") || text.hasSuffix("\r") { text.removeLast() }
            return (range, text)
        }

        func pipeBearing(_ text: String) -> Bool {
            // An escaped pipe is literal content; a row needs a real one.
            var previousWasBackslash = false
            for character in text {
                if character == "|" && !previousWasBackslash { return true }
                previousWasBackslash = (character == "\\") && !previousWasBackslash
            }
            return false
        }

        func isRunTransparentLine(_ text: String) -> Bool {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("<!--")
        }

        // Gather context on both sides of nearby comments. Removing a comment
        // can make a separator and another pipe line physically adjacent.
        var involved: [(range: NSRange, text: String)] = []
        var location = touchedRange.location
        var aboveProbe = nsSource.lineRange(for: NSRange(location: location, length: 0)).location - 1
        var hops = 0
        while aboveProbe >= 0, hops < 3 {
            guard let above = line(at: aboveProbe) else { break }
            involved.append(above)
            if !isRunTransparentLine(above.text) { break }
            aboveProbe = above.range.location - 1
            hops += 1
        }
        while location <= NSMaxRange(touchedRange), let current = line(at: min(location, max(0, nsSource.length - 1))) {
            if involved.last?.range != current.range { involved.append(current) }
            guard NSMaxRange(current.range) > location else { break }
            location = NSMaxRange(current.range)
            if current.range.location > NSMaxRange(touchedRange) { break }
        }
        var belowProbe = involved.last.map { NSMaxRange($0.range) } ?? NSMaxRange(touchedRange)
        hops = 0
        while belowProbe < nsSource.length, hops < 3 {
            guard let below = line(at: belowProbe) else { break }
            involved.append(below)
            if !isRunTransparentLine(below.text) { break }
            belowProbe = NSMaxRange(below.range)
            hops += 1
        }

        // Formation needs a separator shape somewhere in the neighborhood and
        // a pipe-bearing companion; if every involved line already belongs to
        // a known table, the widening path owns it.
        let hasNewSeparator = involved.contains { entry in
            MarkdownTableLineClassifier.isSeparatorShaped(entry.text) && !insideExistingTable(entry.range)
        }
        // A pipe-bearing line right above the separator that opens a headerless table is that
        // table's missing header: the table becomes a headed one, on lines the window never touches.
        let supplyingAHeader = involved.indices.dropFirst().contains { index in
            let separator = involved[index]
            let above = involved[index - 1]
            return MarkdownTableLineClassifier.isSeparatorShaped(separator.text)
                && insideExistingTable(separator.range)
                && !insideExistingTable(above.range)
                && NSMaxRange(above.range) == separator.range.location
                && pipeBearing(above.text)
        }
        guard hasNewSeparator || supplyingAHeader else { return false }
        return involved.contains { entry in
            pipeBearing(entry.text) && !MarkdownTableLineClassifier.isSeparatorShaped(entry.text)
        }
    }

    /// Whether the touched range is on, or line-adjacent to, a definition term or
    /// description. Both the edited line and an immediate neighbor are checked so
    /// editing either half of a `term` / `: description` pair forces the full
    /// reparse the cross-line promotion/demotion needs.
    func editTouchesEmbeddedDelimiterLine(
        source: String,
        plannedRange: NSRange,
        in sortedBlocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange
    ) -> Bool {
        let nsSource = source as NSString
        for block in sortedBlocks {
            switch block.kind {
            case .mathBlock, .fencedCodeBlock, .frontMatter, .htmlBlock, .htmlComment:
                let blockRange = mapped(block.sourceRange)
                guard blockRange.length > 0,
                      NSIntersectionRange(blockRange, plannedRange).length > 0
                      || NSLocationInRange(plannedRange.location, blockRange) else { continue }
                let clampedStart = min(blockRange.location, max(0, nsSource.length - 1))
                let firstLine = nsSource.lineRange(for: NSRange(location: clampedStart, length: 0))
                let lastProbe = min(max(blockRange.location, NSMaxRange(blockRange) - 1), max(0, nsSource.length - 1))
                let lastLine = nsSource.lineRange(for: NSRange(location: lastProbe, length: 0))
                func trimmedText(of lineRange: NSRange) -> String {
                    var text = nsSource.substring(with: lineRange)
                    while text.hasSuffix("\n") || text.hasSuffix("\r") { text.removeLast() }
                    return text.trimmingCharacters(in: .whitespaces)
                }
                // Only ACTUAL delimiter lines are load-bearing: an
                // unterminated block's trailing line is plain content (no
                // closer exists to destroy), and editing it is what the
                // boundary union already windows correctly.
                let firstText = trimmedText(of: firstLine)
                let lastText = trimmedText(of: lastLine)
                let openerShapes: (String) -> Bool
                let closerShapes: (String) -> Bool
                switch block.kind {
                case .mathBlock:
                    openerShapes = { $0.hasPrefix("$$") }
                    closerShapes = { $0 == "$$" }
                case .fencedCodeBlock:
                    openerShapes = { $0.hasPrefix("```") || $0.hasPrefix("~~~") }
                    closerShapes = { $0.hasPrefix("```") || $0.hasPrefix("~~~") }
                case .frontMatter:
                    openerShapes = { $0 == "---" }
                    closerShapes = { $0 == "---" || $0 == "..." }
                case .htmlComment:
                    openerShapes = { $0.hasPrefix("<!--") }
                    closerShapes = { $0.hasSuffix("-->") }
                default:
                    openerShapes = { _ in true }
                    closerShapes = { _ in true }
                }
                let touchesFirst = (NSIntersectionRange(firstLine, plannedRange).length > 0
                    || NSLocationInRange(plannedRange.location, firstLine)) && openerShapes(firstText)
                let touchesLast = firstLine != lastLine
                    && (NSIntersectionRange(lastLine, plannedRange).length > 0
                        || NSLocationInRange(plannedRange.location, lastLine))
                    && closerShapes(lastText)
                if touchesFirst || touchesLast {
                    return true
                }
            default:
                continue
            }
        }
        return false
    }

    /// Definition-pair FORMATION by shape: pre-edit block kinds cannot see a
    /// pair the edit is about to create (an orphan `: description` below the
    /// edited line promotes it to a term the moment the line stops being
    /// claimed by another construct). Checks the POST-edit text: any touched
    /// line or its direct neighbors starting with `:` + space marks the
    /// neighborhood as definition-shaped.
    func editNeighborsDefinitionShape(source: String, touchedRange: NSRange) -> Bool {
        let nsSource = source as NSString
        guard touchedRange.location >= 0, NSMaxRange(touchedRange) <= nsSource.length else { return false }

        func lineIsDescriptionShaped(_ lineRange: NSRange) -> Bool {
            var line = Substring(nsSource.substring(with: lineRange))
            var indent = 0
            while line.first == " ", indent < 3 { line = line.dropFirst(); indent += 1 }
            guard line.first == ":" else { return false }
            let after = line.dropFirst()
            return after.first == " " || after.first == "\t"
        }

        // The line above the window, every line intersecting it, and the
        // line immediately below: a `:`-shaped line in that set pairs with
        // a neighbor whose blockhood the slice can change.
        var probes: [NSRange] = []
        let clampedStart = min(touchedRange.location, max(0, nsSource.length - 1))
        let firstLine = nsSource.lineRange(for: NSRange(location: clampedStart, length: 0))
        if firstLine.location > 0 {
            probes.append(nsSource.lineRange(for: NSRange(location: firstLine.location - 1, length: 0)))
        }
        var cursor = firstLine.location
        while cursor < nsSource.length {
            let lineRange = nsSource.lineRange(for: NSRange(location: cursor, length: 0))
            probes.append(lineRange)
            cursor = NSMaxRange(lineRange)
            if lineRange.location >= NSMaxRange(touchedRange) { break }
        }
        // One extra line below if the loop ended exactly at the boundary.
        if cursor < nsSource.length, probes.last.map({ NSMaxRange($0) <= NSMaxRange(touchedRange) }) ?? false {
            probes.append(nsSource.lineRange(for: NSRange(location: cursor, length: 0)))
        }
        return probes.contains(where: lineIsDescriptionShaped)
    }

    /// Whether a trimmed line interrupts a paragraph run for setext
    /// purposes: quotes, ATX headings, fences, and actual LIST MARKERS.
    /// A bare `-`/`*`/`+` with no following space (e.g. `-| 1 | 2 |`) is
    /// paragraph content and the run continues through it.
    func lineBreaksParagraphRun(_ trimmed: String) -> Bool {
        guard let first = trimmed.first else { return true }
        if first == ">" { return true }
        // `#tag` is text.
        if first == "#" { return MarkdownParser().parseATXHeadingLine(trimmed) != nil }
        // Fence chars break the run only as an actual fence (3+ repeats);
        // a lone backtick/tilde is inline content the run flows through.
        if first == "`" || first == "~" {
            return trimmed.prefix(3).allSatisfy { $0 == first } && trimmed.count >= 3
        }
        if first == "-" || first == "*" || first == "+" {
            let afterMarker = trimmed.dropFirst()
            return afterMarker.isEmpty || afterMarker.first == " " || afterMarker.first == "\t"
        }
        if first.isNumber {
            let digits = trimmed.prefix(while: { $0.isNumber })
            let rest = trimmed.dropFirst(digits.count)
            if rest.first == "." || rest.first == ")" {
                let afterDot = rest.dropFirst()
                return afterDot.isEmpty || afterDot.first == " "
            }
        }
        return false
    }

    /// Whether `range` intersects a fence/math construct without containing
    /// the construct's WHOLE block — the shape that splices a window ending
    /// mid-fence. Containment is judged against the delimiter's enclosing
    /// content block when present (opener + content travel together).
    func windowPartiallySwallowsStructuralDelimiter(
        _ range: NSRange,
        in blocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange
    ) -> Bool {
        for block in blocks {
            switch block.kind {
            case .fencedCodeDelimiter, .fencedCodeBlock, .mathBlockDelimiter, .mathBlock:
                let blockRange = mapped(block.sourceRange)
                guard NSIntersectionRange(range, blockRange).length > 0
                    || NSLocationInRange(blockRange.location, range) else { continue }
                if !(range.location <= blockRange.location
                    && NSMaxRange(range) >= NSMaxRange(blockRange)) {
                    return true
                }
            default:
                continue
            }
        }
        return false
    }

    func editTouchesCommentMarker(
        source: String,
        plannedRange: NSRange,
        in sortedBlocks: [MarkdownBlock]
    ) -> Bool {
        let nsSource = source as NSString
        guard plannedRange.location >= 0, NSMaxRange(plannedRange) <= nsSource.length else { return false }
        var location = plannedRange.location
        let clamped = min(location, max(0, nsSource.length - 1))
        location = nsSource.lineRange(for: NSRange(location: clamped, length: 0)).location
        while location < nsSource.length {
            let lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
            let line = nsSource.substring(with: lineRange)
            if line.contains("<!--") || line.contains("-->") {
                // A line already INSIDE a known comment is the widening
                // path's job; a marker on any other touched line can form
                // or destroy a pairing with lines outside the window.
                let insideKnownComment = sortedBlocks.contains { block in
                    block.kind == .htmlComment
                        && NSIntersectionRange(block.sourceRange, lineRange).length > 0
                }
                if !insideKnownComment { return true }
            }
            guard NSMaxRange(lineRange) > location else { break }
            location = NSMaxRange(lineRange)
            if location > NSMaxRange(plannedRange) { break }
        }
        return false
    }

    func editTouchesDelimiterRun(source: String, editRange: NSRange, editDelta: Int) -> Bool {
        let nsSource = source as NSString
        let insertedLength = max(0, editRange.length + editDelta)
        let start = editRange.location
        func isDelimiter(_ c: unichar) -> Bool { c == 96 || c == 42 || c == 95 || c == 36 } // ` * _ $
        if start > 0, start - 1 < nsSource.length,
           isDelimiter(nsSource.character(at: start - 1)) { return true }
        let afterIndex = start + insertedLength
        if afterIndex < nsSource.length, isDelimiter(nsSource.character(at: afterIndex)) { return true }
        if insertedLength > 0, start + insertedLength <= nsSource.length {
            let inserted = nsSource.substring(with: NSRange(location: start, length: insertedLength))
            if inserted.contains("`") || inserted.contains("*") || inserted.contains("_") || inserted
                .contains("$") { return true }
        }
        return false
    }

    func editTouchesDefinitionList(_ range: NSRange, in sortedBlocks: [MarkdownBlock]) -> Bool {
        for block in sortedBlocks {
            if block.sourceRange.location > range.upperBound + 2 {
                break
            }
            switch block.kind {
            case .definitionTerm, .definitionDescription:
                let r = block.sourceRange
                let gap = NSMaxRange(r) <= range.location
                    ? range.location - NSMaxRange(r)
                    : r.location - NSMaxRange(range)
                let adjacent = NSIntersectionRange(r, range).length > 0
                    || NSLocationInRange(r.location, range)
                    || (0...2).contains(gap)
                if adjacent {
                    return true
                }
            default:
                break
            }
        }
        return false
    }
}

extension MarkdownReparseWindowPlanner {
    /// Characters of constructs that can open on one line of a paragraph or quote and close on
    /// another: emphasis, strikethrough, math, code, links and inline HTML.
    private static func pairsAcrossSoftBreaks(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "$"),
             UInt8(ascii: "`"), UInt8(ascii: "["), UInt8(ascii: "<"): true
        default: false
        }
    }

    enum RunExpansion {
        case none
        case expand(NSRange)
        case full
    }

    /// The multi-line emphasis pass joins runs of consecutive same-kind
    /// blocks (paragraph or quote, with its callouts). When a run the window touches carries a
    /// pairing delimiter (* _ $ [ or a code fence), the window must cover that whole run; a run
    /// longer than 64 blocks falls back to a full parse. A window can touch
    /// several runs (edits batched between two parses, or an edit at a run's
    /// edge), and each gets the same treatment: expanding only the first would
    /// leave a span that pairs across the others unparsed.
    func emphasisRunExpansion(
        source: String,
        plannedRange: NSRange,
        sortedBlocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange
    ) -> RunExpansion {
        guard !sortedBlocks.isEmpty else { return .none }
        let nsSource = source as NSString

        // A fence above a callout can turn the callout into code, so it belongs to its quote.
        enum Run { case paragraph, quote }
        func run(_ index: Int) -> Run? {
            switch sortedBlocks[index].kind {
            case .paragraph: .paragraph
            case .quote, .alert: .quote
            default: nil
            }
        }

        var expansion: NSRange?
        var scanned = 0
        while scanned < sortedBlocks.count {
            // Anchor: the next run-kind block whose mapped range touches the window. Blocks are
            // source-ordered and `mapped` is monotone, so the scan stops once a block starts past
            // the window instead of visiting the rest of the document on every keystroke.
            var anchorCandidate: Int?
            var index = scanned
            while index < sortedBlocks.count {
                let mappedRange = mapped(sortedBlocks[index].sourceRange)
                if mappedRange.location > NSMaxRange(plannedRange) { break }
                if run(index) != nil, NSIntersectionRange(mappedRange, plannedRange).length > 0 {
                    anchorCandidate = index
                    break
                }
                index += 1
            }
            guard let anchorIndex = anchorCandidate else { break }
            let anchorRun = run(anchorIndex)

            var first = anchorIndex
            var steps = 0
            while first > 0, run(first - 1) == anchorRun, steps < 64 {
                first -= 1
                steps += 1
            }
            if steps >= 64 { return .full }
            var last = anchorIndex
            steps = 0
            while last + 1 < sortedBlocks.count, run(last + 1) == anchorRun, steps < 64 {
                last += 1
                steps += 1
            }
            if steps >= 64 { return .full }
            scanned = last + 1

            let runRange = NSUnionRange(mapped(sortedBlocks[first].sourceRange), mapped(sortedBlocks[last].sourceRange))
            let clamped = NSIntersectionRange(runRange, NSRange(location: 0, length: nsSource.length))
            guard clamped.length > 0 else { continue }
            let text = nsSource.substring(with: clamped)
            // An indented line of a quote is code or text depending on the lines above it.
            guard text.utf8.contains(where: Self.pairsAcrossSoftBreaks)
                || anchorRun == .quote && MarkdownQuotedIndentedCode.mayBeIn(text) else { continue }
            expansion = expansion.map { NSUnionRange($0, clamped) } ?? clamped
        }
        return expansion.map(RunExpansion.expand) ?? .none
    }
}

extension MarkdownReparseWindowPlanner {
    /// A touched line whose alert-opener shape (`> [!`) DISAGREES with its
    /// prior blockhood: forming an opener absorbs the quote run below;
    /// destroying one releases it. Typing INSIDE an existing alert keeps
    /// shape and prior kind agreeing, so it stays windowed.
    func editChangesAlertOpenerShape(
        source: String,
        plannedRange: NSRange,
        sortedBlocks: [MarkdownBlock],
        mapped: (NSRange) -> NSRange
    ) -> Bool {
        let nsSource = source as NSString
        guard plannedRange.location >= 0, NSMaxRange(plannedRange) <= nsSource.length else { return false }
        var location = nsSource.lineRange(
            for: NSRange(location: min(plannedRange.location, max(0, nsSource.length - 1)), length: 0)
        ).location
        while location < nsSource.length {
            let lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
            let trimmed = nsSource.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
            let shapedNow = trimmed.hasPrefix("> [!") || trimmed.hasPrefix(">[!")
            let wasAlert = sortedBlocks.contains { block in
                if case .alert = block.kind {
                    return NSIntersectionRange(mapped(block.sourceRange), lineRange).length > 0
                }
                return false
            }
            if shapedNow != wasAlert { return true }
            guard NSMaxRange(lineRange) > location else { break }
            location = NSMaxRange(lineRange)
            if location > NSMaxRange(plannedRange) { break }
        }
        return false
    }
}

extension MarkdownReparseWindowPlanner {
    func editMayFormLeadingFrontMatter(
        source: String,
        plannedRange: NSRange,
        sortedBlocks: [MarkdownBlock]
    ) -> Bool {
        let nsSource = source as NSString
        guard nsSource.length > 0 else { return false }
        let firstLine = nsSource.lineRange(for: NSRange(location: 0, length: 0))
        let opener = nsSource.substring(with: firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard opener == "---" || opener == "+++" else { return false }
        guard !sortedBlocks.contains(where: { $0.kind == .frontMatter }) else { return false }
        // Head region: the first 64 lines.
        var location = NSMaxRange(firstLine)
        var lines = 1
        while location < nsSource.length, lines < 64 {
            location = NSMaxRange(nsSource.lineRange(for: NSRange(location: location, length: 0)))
            lines += 1
        }
        return plannedRange.location < location
    }
}
