import AppKit

extension MarkdownTextView {
    /// True when the character at `location` is concealed markup — rendered at
    /// the near-zero conceal font (`concealedMarkupFontSize`), so it occupies a
    /// real character position but ~no width. The caret should step over such a
    /// run in one press rather than appear to stall on a sub-pixel position.
    private func isConcealedMarkup(at location: Int) -> Bool {
        guard let textStorage, location >= 0, location < textStorage.length else { return false }
        // An inline-image-glyph carrier (inline math `$…$`, an image, an emoji,
        // ruby) keeps the body font on its first character to reserve the glyph's
        // width, while the rest of its source collapses to the conceal font. Treat
        // the carrier as part of the concealed run so the caret steps cleanly past
        // the whole glyph in one press instead of stalling just inside it (between
        // the carrier and its collapsed tail).
        if textStorage.attribute(.hiMarkdownInlineImageGlyph, at: location, effectiveRange: nil) != nil
            || textStorage.attribute(.hiMarkdownQuoteMetricsCarrier, at: location, effectiveRange: nil) != nil {
            return true
        }
        let font = textStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont
        return (font?.pointSize ?? 100) < 1
    }

    override func moveRight(_ sender: Any?) {
        isAdjustingCaretAcrossConcealedRuns = true
        defer { isAdjustingCaretAcrossConcealedRuns = false }
        super.moveRight(sender)
        if jumpOverGeneratedBlockIfInside(forward: true) { return }
        if jumpOverFrozenTableIfInside(forward: true) { return }
        skipConcealedMarkup(forward: true)
    }

    override func moveLeft(_ sender: Any?) {
        isAdjustingCaretAcrossConcealedRuns = true
        defer { isAdjustingCaretAcrossConcealedRuns = false }
        super.moveLeft(sender)
        if jumpOverGeneratedBlockIfInside(forward: false) { return }
        if jumpOverFrozenTableIfInside(forward: false) { return }
        skipConcealedMarkup(forward: false)
        stepBeforeFrozenBlockMarkupIfNeeded()
    }

    // Vertical moves can land the caret among a frozen table's concealed rows,
    // or inside a concealed heading/quote/list marker run (which renders at
    // ~0.01 pt), where typing would silently edit the hidden source. Step over
    // the block / concealed run in the travel direction, exactly like the
    // horizontal moves (moveLeft/moveRight).
    override func moveUp(_ sender: Any?) {
        isAdjustingCaretAcrossConcealedRuns = true
        defer { isAdjustingCaretAcrossConcealedRuns = false }
        super.moveUp(sender)
        if jumpOverGeneratedBlockIfInside(forward: false) { return }
        if jumpOverFrozenTableIfInside(forward: false) { return }
        // A vertical move should land on the line it moved to, at the content
        // start — not cross BACK over a line-start marker to the previous line
        // (which stepBeforeFrozenBlockMarkupIfNeeded does, skipping the line).
        // So skip toward content (forward), like moveDown.
        skipConcealedMarkup(forward: true)
        snapCaretPastFrozenBlockMarkup()
    }

    override func moveDown(_ sender: Any?) {
        isAdjustingCaretAcrossConcealedRuns = true
        defer { isAdjustingCaretAcrossConcealedRuns = false }
        super.moveDown(sender)
        if jumpOverGeneratedBlockIfInside(forward: true) { return }
        if jumpOverFrozenTableIfInside(forward: true) { return }
        skipConcealedMarkup(forward: true)
        snapCaretPastFrozenBlockMarkup()
    }

    func jumpOverGeneratedBlockIfInside(forward: Bool) -> Bool {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText(),
              let target = generatedBlockCaretRedirect(at: caret.location, forward: forward) else { return false }
        let range = NSRange(location: target, length: 0)
        setSelectedRange(range)
        scrollRangeToVisible(range)
        return true
    }

    /// Find editable text on either side of a generated line. Keep its full
    /// presentation in place while navigation passes over its hidden source.
    func generatedBlockCaretRedirect(at location: Int, forward: Bool = true) -> Int? {
        guard let storage = textStorage, location >= 0, location <= storage.length else { return nil }
        // Most positions are ordinary text. Check the attributes before
        // retrieving the source string or scanning across line boundaries.
        guard hasGeneratedBlockLine(at: location) || hasGeneratedBlockLine(at: location - 1) else { return nil }
        let source = storage.string as NSString
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        guard hasGeneratedBlockLine(at: line.location) else { return nil }
        return editableCaret(beside: line, in: source, forward: forward)
    }

    func hasGeneratedBlockLine(at index: Int) -> Bool {
        guard let storage = textStorage, index >= 0, index < storage.length else { return false }
        return storage.attribute(.hiMarkdownGeneratedBlockLine, at: index, effectiveRange: nil) != nil
    }

    private func editableCaret(
        beside line: NSRange,
        in source: NSString,
        forward: Bool,
        allowsOppositeDirection: Bool = true
    ) -> Int? {
        guard let storage = textStorage else { return nil }
        func boundary(forward: Bool) -> Int? {
            var cursor = forward ? NSMaxRange(line) : line.location
            while forward ? cursor < source.length : cursor > 0 {
                let neighbor = source.lineRange(for: NSRange(location: forward ? cursor : cursor - 1, length: 0))
                let start = neighbor.location
                if let table = frozenTableBlock(containing: start), NSLocationInRange(start, table) {
                    cursor = forward ? NSMaxRange(source.lineRange(for: table)) : table.location
                    continue
                }
                if !hasGeneratedBlockLine(at: start),
                   storage.attribute(.hiMarkdownParagraphSeparatorBlank, at: start, effectiveRange: nil) == nil {
                    if let block = structuredCaretNeighbor(at: start) {
                        switch block.kind {
                        case .heading:
                            return forward ? block.contentRange.location : NSMaxRange(block.contentRange)
                        case .fencedCodeBlock(let language)
                            where language?.lowercased() != "mermaid" && language?.lowercased() != "math" && block
                            .contentRange.length > 0:
                            return forward ? block.contentRange.location : NSMaxRange(block.contentRange)
                        default:
                            cursor = forward
                                ? NSMaxRange(source.lineRange(for: block.sourceRange))
                                : block.sourceRange.location
                            continue
                        }
                    }
                    if let codeContent = codeFenceContentRedirect(forCharacterIndex: start) { return codeContent }
                    if forward {
                        return frozenBlockMarkupCaretRedirect(forCharacterIndex: start) ?? start
                    }
                    return NSMaxRange(MarkdownBlockEditor.lineContentRange(in: source, lineRange: neighbor))
                }
                cursor = forward ? NSMaxRange(neighbor) : start
            }
            // A trailing newline provides an editable empty line after the
            // block, even though it has no character to carry attributes.
            if forward, source.length > 0 {
                let last = source.character(at: source.length - 1)
                if last == 0x0A || last == 0x0D { return source.length }
            }
            return nil
        }
        return boundary(forward: forward) ?? (allowsOppositeDirection ? boundary(forward: !forward) : nil)
    }

    /// A neighboring line can be a delimiter in a larger block. Use the
    /// parsed content boundaries for editable blocks and skip rendered objects
    /// or metadata whose source would be changed by ordinary typing here.
    private func structuredCaretNeighbor(at location: Int) -> MarkdownBlock? {
        guard hasCurrentTableGridSource,
              let blocks = markdownContainer?.lastRenderedReparseBlocks,
              let index = markdownContainer?.lastRenderedBlockIndex else { return nil }
        let probe = NSRange(location: location, length: 0)
        for candidate in index.candidateIndices(touching: probe) {
            let block = blocks[candidate]
            guard NSLocationInRange(location, block.sourceRange) else { continue }
            switch block.kind {
            case .heading, .fencedCodeBlock, .mathBlock, .frontMatter, .htmlComment:
                return block
            default:
                continue
            }
        }
        return nil
    }

    override func selectionRange(forProposedRange proposed: NSRange, granularity: NSSelectionGranularity) -> NSRange {
        let range = super.selectionRange(forProposedRange: proposed, granularity: granularity)
        // Word or paragraph selection over the concealed carrier should never
        // select only a pipe and highlight a different extent on screen.
        guard granularity != .selectByCharacter, range.location != NSNotFound,
              let table = frozenTableBlock(containing: range.location), NSLocationInRange(range.location, table),
              NSMaxRange(range) <= NSMaxRange(table) else { return range }
        guard let caret = editableCaretBesideFrozenTable(table, forward: true) else { return table }
        return NSRange(location: caret, length: 0)
    }

    func editableCaretBesideFrozenTable(_ table: NSRange, forward: Bool) -> Int? {
        let source = string as NSString
        return editableCaret(beside: source.lineRange(for: table), in: source, forward: forward)
    }

    /// Snaps a plain caret that landed inside a frozen block-marker run to its
    /// content start. `skipConcealedMarkup` misses a bullet/checkbox marker whose
    /// carrier keeps the body font (to reserve the glyph's width), so a vertical
    /// landing there is caught here. Unlike the selection normalizer this is not
    /// gated on `isAdjustingCaretAcrossConcealedRuns`, so it runs during the walk.
    private func snapCaretPastFrozenBlockMarkup() {
        guard selectedRange().length == 0, !hasMarkedText(),
              let redirect = frozenBlockMarkupCaretRedirect(forCharacterIndex: selectedRange().location),
              redirect != selectedRange().location else { return }
        setSelectedRange(NSRange(location: redirect, length: 0))
    }

    /// A frozen table renders as one image whose source rows are concealed: the
    /// header line is a tall clear-font carrier, the rest collapse to near-zero
    /// height. The caret has no business resting among those rows, so an arrow key
    /// that lands inside the table steps the caret to the block's far edge in one
    /// press (a giant caret crawling the pipe rows is the symptom this prevents).
    /// The table is edited by clicking; math/mermaid blocks reveal their source on
    /// caret entry instead, so their carriers are not `caretSkipsBlock` and are
    /// not jumped. Returns true when it moved the caret.
    func jumpOverFrozenTableIfInside(forward: Bool) -> Bool {
        guard selectedRange().length == 0, !hasMarkedText(),
              let table = frozenTableBlock(containing: selectedRange().location) else {
            return false
        }
        let source = string as NSString
        let lines = source.lineRange(for: table)
        let target = editableCaret(beside: lines, in: source, forward: forward, allowsOppositeDirection: false)
            ?? (forward ? NSMaxRange(table) : table.location)
        let range = NSRange(location: target, length: 0)
        guard range != selectedRange() else { return false }
        setSelectedRange(range)
        scrollRangeToVisible(range)
        return true
    }

    /// Source shown as one grid. The renderer marks both ordinary and quoted
    /// tables, so repeated arrow keys never reparse rows to find the carrier.
    func frozenTableBlock(containing location: Int) -> NSRange? {
        guard let storage = textStorage, (0...storage.length).contains(location) else { return nil }
        let probe: Int
        if location < storage.length,
           storage.attribute(.hiMarkdownRenderedTable, at: location, effectiveRange: nil) != nil {
            probe = location
        } else if location > 0,
                  storage.attribute(.hiMarkdownRenderedTable, at: location - 1, effectiveRange: nil) != nil {
            probe = location - 1
        } else {
            return nil
        }
        var range = NSRange(location: 0, length: 0)
        _ = storage.attribute(
            .hiMarkdownRenderedTable,
            at: probe,
            longestEffectiveRange: &range,
            in: NSRange(location: 0, length: storage.length)
        )
        return range
    }

    func renderedBlockRange(at location: Int) -> NSRange? {
        if hasGeneratedBlockLine(at: location) {
            let source = string as NSString
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            return MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        }
        return frozenTableBlock(containing: location)
    }

    /// After a horizontal caret move, advances past a contiguous run of concealed
    /// markup in the move direction so a single arrow press always produces a
    /// visible caret move (e.g. crossing the `**` of bold, or a link's hidden
    /// `](url)` tail, lands on real content rather than inside the hidden run).
    ///
    /// Only acts on a plain caret (zero-length selection) and never during IME
    /// composition; a Shift-arrow range selection keeps its literal extent.
    func skipConcealedMarkup(forward: Bool) {
        guard let textStorage, selectedRange().length == 0, !hasMarkedText() else { return }
        var location = selectedRange().location
        if forward {
            while location < textStorage.length, isConcealedMarkup(at: location) {
                location += 1
            }
        } else {
            while location > 0, isConcealedMarkup(at: location - 1) {
                location -= 1
            }
        }
        if location != selectedRange().location {
            setSelectedRange(NSRange(location: location, length: 0))
        }
    }

    /// When a click lands on a code block's concealed ``` fence line, the caret
    /// location to redirect it to: the start of the first content line for the
    /// opening fence, or the end of the last content line for the closing fence.
    ///
    /// A fenced block's opening/closing fences are concealed (near-zero font) but
    /// still occupy real character positions at the panel's top and bottom edges,
    /// and the panel draws padding above/below them. A click in that padding maps
    /// to the concealed fence line and — without this redirect — seeds the caret
    /// inside the fence's source, flipping the literal ``` back into view. The
    /// fence carries no information the rendered panel doesn't (the language is
    /// edited through its label), so a click is steered onto the editable code
    /// instead. Returns nil when the click is not on a code fence line.
    func codeFenceContentRedirect(forCharacterIndex characterIndex: Int) -> Int? {
        guard let textStorage, textStorage.length > 0 else { return nil }
        let clamped = min(max(0, characterIndex), textStorage.length - 1)
        guard textStorage.attribute(.hiMarkdownCodeBlock, at: clamped, effectiveRange: nil) != nil,
              isConcealedMarkup(at: clamped) else {
            return nil
        }
        var blockRange = NSRange(location: 0, length: 0)
        _ = textStorage.attribute(
            .hiMarkdownCodeBlock,
            at: clamped,
            longestEffectiveRange: &blockRange,
            in: NSRange(location: 0, length: textStorage.length)
        )
        // A block rendered as an image (a Mermaid diagram is a fenced code block
        // drawn as a diagram) is not editable code — a click there should reveal
        // its source the normal way, not be steered onto a "content line". Skip
        // the redirect when the block carries a block-image glyph.
        var rendersAsImage = false
        textStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: blockRange) { value, _, stop in
            if value != nil { rendersAsImage = true; stop.pointee = true }
        }
        if rendersAsImage { return nil }
        let source = textStorage.string as NSString
        func isLineBreak(_ index: Int) -> Bool {
            guard index >= 0, index < source.length else { return false }
            let c = source.character(at: index)
            return c == 0x0A || c == 0x0D
        }
        // First content character: past the concealed opening fence, then past the
        // unconcealed newline that terminates the fence line, so the caret lands at
        // the start of the first code line rather than at the fence line's own end.
        var firstContent = blockRange.location
        while firstContent < NSMaxRange(blockRange), isConcealedMarkup(at: firstContent) {
            firstContent += 1
        }
        while firstContent < NSMaxRange(blockRange), isLineBreak(firstContent) {
            firstContent += 1
        }
        guard firstContent < NSMaxRange(blockRange), !isConcealedMarkup(at: firstContent) else { return nil }
        if clamped < firstContent {
            return firstContent
        }
        // Click on the closing fence: land at the end of the last content line
        // (before the newline that precedes the concealed closing fence).
        var lastContent = NSMaxRange(blockRange)
        while lastContent > firstContent, isConcealedMarkup(at: lastContent - 1) {
            lastContent -= 1
        }
        while lastContent > firstContent, isLineBreak(lastContent - 1) {
            lastContent -= 1
        }
        return lastContent
    }

    func paragraphSeparatorCaretLocation(forCharacterIndex characterIndex: Int) -> Int? {
        guard let textStorage, textStorage.length > 0 else { return nil }
        let clamped = min(max(0, characterIndex), textStorage.length - 1)
        // Most characters carry no such attribute, and the longest effective range of an absent
        // attribute runs to the nearest character that has one, which makes AppKit fix the
        // attributes of the whole stretch. Ask for the range only after a single-index lookup
        // finds the attribute.
        guard textStorage.attribute(.hiMarkdownParagraphSeparatorBlank, at: clamped, effectiveRange: nil) != nil else {
            return nil
        }
        var effectiveRange = NSRange(location: 0, length: 0)
        _ = textStorage.attribute(
            .hiMarkdownParagraphSeparatorBlank,
            at: clamped,
            longestEffectiveRange: &effectiveRange,
            in: NSRange(location: 0, length: textStorage.length)
        )
        return min(NSMaxRange(effectiveRange), textStorage.length)
    }

    @discardableResult
    func normalizeParagraphSeparatorCaretIfNeeded() -> Bool {
        guard selectedRange().length == 0, !hasMarkedText(),
              let redirectedLocation = paragraphSeparatorCaretLocation(forCharacterIndex: selectedRange().location),
              redirectedLocation != selectedRange().location else {
            return false
        }
        setSelectedRange(NSRange(location: redirectedLocation, length: 0))
        return true
    }
}

extension MarkdownTextView {
    /// Selection-change normalizer for clicks and programmatic moves that
    /// land the caret among a frozen table's concealed rows (a click right
    /// of the grid image, the context-menu caret seed): snap to the end of
    /// the block, where the caret is visible and typing edits real text.
    /// Suppressed during the arrow-key walks, which jump directionally.
    func normalizeFrozenTableCaretIfNeeded() -> Bool {
        guard !isAdjustingCaretAcrossConcealedRuns, !hasMarkedText() else { return false }
        let caret = selectedRange()
        guard caret.length == 0 else { return false }
        // The block's first line is the visible carrier; only a caret PAST
        // that line's end (among collapsed rows) is invisible and unsafe.
        guard let table = frozenTableBlock(containing: caret.location) else { return false }
        let firstRow = (string as NSString).lineRange(for: NSRange(location: table.location, length: 0))
        guard caret.location >= NSMaxRange(firstRow) else { return false }
        return jumpOverFrozenTableIfInside(forward: true)
    }
}

extension MarkdownTextView {
    // Shift-arrow selection growth across a FROZEN marker run (`# `, `- `,
    // `- [ ] `, `> `) was invisible: frozen markup never reveals, so the
    // newly selected characters render at 0.01 pt — two presses gave no
    // feedback, then typing silently deleted the marker. When a growth
    // press lands the moving endpoint inside a frozen run, extend it past
    // the run in the travel direction so every press moves visibly.
    // Shrinking presses are left untouched (re-expanding would fight them).
    override func moveLeftAndModifySelection(_ sender: Any?) {
        let previousLength = selectedRange().length
        super.moveLeftAndModifySelection(sender)
        expandSelectionEndpointPastFrozenMarkup(forward: false, previousLength: previousLength)
    }

    override func moveRightAndModifySelection(_ sender: Any?) {
        let previousLength = selectedRange().length
        super.moveRightAndModifySelection(sender)
        expandSelectionEndpointPastFrozenMarkup(forward: true, previousLength: previousLength)
    }

    override func moveUpAndModifySelection(_ sender: Any?) {
        let previousLength = selectedRange().length
        super.moveUpAndModifySelection(sender)
        expandSelectionEndpointPastFrozenMarkup(forward: false, previousLength: previousLength)
    }

    override func moveDownAndModifySelection(_ sender: Any?) {
        let previousLength = selectedRange().length
        super.moveDownAndModifySelection(sender)
        expandSelectionEndpointPastFrozenMarkup(forward: true, previousLength: previousLength)
    }

    private func expandSelectionEndpointPastFrozenMarkup(forward: Bool, previousLength: Int) {
        guard let textStorage, !hasMarkedText() else { return }
        var range = selectedRange()
        guard range.length > previousLength, range.length > 0 else { return }
        if forward {
            var end = NSMaxRange(range)
            guard end > 0, end <= textStorage.length, isFrozenBlockMarkup(at: end - 1) else { return }
            while end < textStorage.length, isFrozenBlockMarkup(at: end) { end += 1 }
            guard end != NSMaxRange(range) else { return }
            range.length = end - range.location
        } else {
            var start = range.location
            guard start < textStorage.length, isFrozenBlockMarkup(at: start) else { return }
            while start > 0, isFrozenBlockMarkup(at: start - 1) { start -= 1 }
            guard start != range.location else { return }
            range.length += range.location - start
            range.location = start
        }
        setSelectedRange(range)
    }

    private func isFrozenBlockMarkup(at location: Int) -> Bool {
        guard let textStorage, location >= 0, location < textStorage.length else { return false }
        return textStorage.attribute(.hiMarkdownFrozenBlockMarkup, at: location, effectiveRange: nil) != nil
    }
}
