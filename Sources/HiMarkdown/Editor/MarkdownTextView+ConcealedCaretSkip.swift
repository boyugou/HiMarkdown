import AppKit
import MarkdownRender

extension MarkdownTextView {
    /// True when the character at `location` is concealed markup — rendered at
    /// the near-zero conceal font (`concealedMarkupFontSize`), so it occupies a
    /// real character position but ~no width. The caret should step over such a
    /// run in one press rather than appear to stall on a sub-pixel position.
    func isConcealedMarkup(at location: Int) -> Bool {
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

    func jumpOverGeneratedBlockIfInside(forward: Bool) -> Bool {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText(),
              let target = generatedBlockCaretRedirect(at: caret.location, forward: forward) else { return false }
        if target == caret.location { return isAdjustingCaretAcrossConcealedRuns }
        guard settleCaret(at: target, forward: forward) else { return false }
        scrollRangeToVisible(selectedRange())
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

    /// A concealed closing fence, like a rule, can leave no line to write on.
    /// Only its outside edge gets a paragraph. A position on the marker still
    /// belongs to the last code line, and an actual trailing newline stands alone.
    func hasBlockWritingEdge(at location: Int) -> Bool {
        guard let length = textStorage?.length, length > 0 else { return false }
        if location == 0 { return hasGeneratedBlockLine(at: 0) }
        guard location == length else { return false }
        return hasGeneratedBlockLine(at: length - 1) || codeFenceEdge(at: length) == .closing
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
        if let next = boundary(forward: forward) { return next }
        // A click inside a block prefers nearby prose. An arrow must not
        // reverse direction and send typing back to the previous line.
        if isAdjustingCaretAcrossConcealedRuns {
            let edge = forward ? source.length : 0
            if hasBlockWritingEdge(at: edge) || frozenTableBlock(containing: edge) != nil {
                return edge
            }
        }
        return allowsOppositeDirection ? boundary(forward: !forward) : nil
    }

    /// A neighboring line can be a delimiter in a larger block. Use the
    /// parsed content boundaries for editable blocks and skip rendered objects
    /// or metadata whose source would be changed by ordinary typing here.
    private func structuredCaretNeighbor(at location: Int) -> MarkdownBlock? {
        guard hasCurrentRenderedSource,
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
        guard settleCaret(at: target, forward: forward) else { return false }
        scrollRangeToVisible(selectedRange())
        return true
    }

    /// Source shown as one grid. The renderer marks both ordinary and quoted
    /// tables, so repeated arrow keys never reparse rows to find the carrier.
    func frozenTableBlock(containing location: Int) -> NSRange? {
        tableBlock(containing: location, markedBy: .hiMarkdownRenderedTable)
    }

    func tableBlock(containing location: Int, markedBy attribute: NSAttributedString.Key) -> NSRange? {
        guard let storage = textStorage, (0...storage.length).contains(location) else { return nil }
        let probe: Int
        if location < storage.length,
           storage.attribute(attribute, at: location, effectiveRange: nil) != nil {
            probe = location
        } else if location > 0,
                  storage.attribute(attribute, at: location - 1, effectiveRange: nil) != nil {
            probe = location - 1
        } else {
            return nil
        }
        var range = NSRange(location: 0, length: 0)
        _ = storage.attribute(
            attribute,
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

    /// Includes the insertion position just after a marker. The line break
    /// carries the edge too, but the empty paragraph *after* it is editable.
    func codeFenceEdge(at location: Int) -> MarkdownCodeFenceEdge? {
        guard let storage = textStorage, storage.length > 0, (0...storage.length).contains(location) else { return nil }
        let index = min(location, storage.length - 1)
        guard let edge = storage.attribute(
            .hiMarkdownCodeFenceEdge, at: index, effectiveRange: nil
        ) as? MarkdownCodeFenceEdge else { return nil }
        if location == storage.length {
            let last = (storage.string as NSString).character(at: index)
            if last == 10 || last == 13 { return nil }
        }
        if hasCurrentRenderedSource { return edge }
        // An arrow can arrive before a pending render. The marker may
        // have survived the edit, or its old attributes may be on new text.
        guard isAdjustingCaretAcrossConcealedRuns, !hasMarkedText(),
              let container = markdownContainer, !container.isApplyingRendering,
              !container.isApplyingStructuredEdit, !container.isApplyingExternalUpdate else { return nil }
        container.applyMarkdownRendering(preservingSelection: true)
        guard hasCurrentRenderedSource, index < storage.length else { return nil }
        return storage.attribute(.hiMarkdownCodeFenceEdge, at: index, effectiveRange: nil) as? MarkdownCodeFenceEdge
    }

    /// A click on the top or bottom padding goes to the nearest code row.
    /// Its newline can be the only character in an empty row.
    func codeFenceContentRedirect(forCharacterIndex characterIndex: Int) -> Int? {
        guard let edge = codeFenceEdge(at: characterIndex) else { return nil }
        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: characterIndex, length: 0))
        switch edge {
        case .opening:
            let next = NSMaxRange(line)
            guard next < source.length, codeFenceEdge(at: next) == nil else { return nil }
            return frozenBlockMarkupCaretRedirect(forCharacterIndex: next) ?? next
        case .closing:
            guard line.location > 0 else { return nil }
            let previous = source.lineRange(for: NSRange(location: line.location - 1, length: 0))
            guard codeFenceEdge(at: previous.location) == nil else { return nil }
            return NSMaxRange(MarkdownBlockEditor.lineContentRange(in: source, lineRange: previous))
        }
    }

    /// Cross a panel edge in either direction without editing the document.
    func skipCodeFenceLine(forward: Bool) {
        let caret = selectedRange().location
        guard let edge = codeFenceEdge(at: caret) else { return }
        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: caret, length: 0))
        let intoCode = (edge == .opening) == forward
        let outside = intoCode
            ? nil
            : editableCaret(
                beside: line, in: source, forward: forward, allowsOppositeDirection: false
            )
        if let target = outside ?? codeFenceContentRedirect(forCharacterIndex: caret)
            ?? editableCaret(beside: line, in: source, forward: forward) {
            settleCaret(at: target, forward: forward)
        } else if edge == .opening, line.location == 0, codeFenceEdge(at: source.length) == .closing,
                  NSMaxRange(line) == source.lineRange(for: NSRange(location: source.length - 1, length: 0)).location {
            // Adjacent delimiters contain no editable row, unlike a panel
            // with one empty line. Never strand the caret in its opener.
            settleCaret(at: source.length)
        }
    }

    func paragraphSeparatorCaretLocation(forCharacterIndex characterIndex: Int) -> Int? {
        paragraphSeparatorRange(at: characterIndex).map { caretBoundary(near: NSMaxRange($0)) }
    }

    func paragraphSeparatorRange(at characterIndex: Int) -> NSRange? {
        hiddenRange(.hiMarkdownParagraphSeparatorBlank, at: characterIndex)
    }

    /// After the deletion of a line break, the end of a line of text holds the line break of
    /// the hidden blank line until the next render. The caret is not on that blank line.
    private func isBehindText(_ location: Int) -> Bool {
        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let before = NSRange(location: line.location, length: location - line.location)
        return source.rangeOfCharacter(from: .whitespaces.inverted, range: before).location != NSNotFound
    }

    @discardableResult
    func normalizeParagraphSeparatorCaretIfNeeded() -> Bool {
        let caret = selectedRange()
        guard !isAdjustingCaretAcrossConcealedRuns, caret.length == 0, !hasMarkedText(),
              let redirectedLocation = paragraphSeparatorCaretLocation(forCharacterIndex: caret.location),
              !isBehindText(caret.location) else {
            return false
        }
        return settleCaret(at: redirectedLocation)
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
        prepareForVerticalCodeMovement()
        let previousLength = selectedRange().length
        super.moveUpAndModifySelection(sender)
        expandSelectionEndpointPastFrozenMarkup(forward: false, previousLength: previousLength)
    }

    override func moveDownAndModifySelection(_ sender: Any?) {
        prepareForVerticalCodeMovement()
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
