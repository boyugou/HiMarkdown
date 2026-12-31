import AppKit
import MarkdownRender

extension MarkdownTextView {
    enum RenderedBlockSelectionGesture {
        case keyboard(original: NSRange?, byWord: Bool)
        case pointer
    }

    override func doCommand(by selector: Selector) {
        if wikilinkNames.perform(selector) { return }
        // AppKit uses this suffix for native range-extension commands,
        // including word, paragraph, and document movement.
        let command = NSStringFromSelector(selector)
        if command.hasPrefix("move") || command.hasPrefix("delete") {
            settleInlineMarkupBeforeCommand(byWord: command.contains("Word"))
        }
        guard command.hasSuffix("AndModifySelection:") else {
            super.doCommand(by: selector)
            return
        }
        let original = selectedRanges.count == 1 ? selectedRange() : nil
        withRenderedBlockSelection(.keyboard(original: original, byWord: command.hasPrefix("moveWord"))) {
            super.doCommand(by: selector)
        }
    }

    /// Native selection and document jumps need the bounds of the current
    /// projection even if the preceding key only queued a render.
    func prepareForBlockNavigation() {
        guard let container = markdownContainer, !container.sourceCodeMode, !hasMarkedText(),
              !container.isApplyingRendering, !container.isApplyingExternalUpdate, !container.isApplyingStructuredEdit,
              container.lastRenderedTextVersion != container.textVersion else { return }
        container.applyMarkdownRendering(preservingSelection: true)
    }

    func withRenderedBlockSelection(_ gesture: RenderedBlockSelectionGesture, perform action: () -> Void) {
        prepareForBlockNavigation()
        let previous = renderedBlockSelectionGesture
        renderedBlockSelectionGesture = gesture
        defer { renderedBlockSelectionGesture = previous }
        action()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if let container = markdownContainer, let edge = container.navigatedBlockEdge,
           ranges.count != 1 || ranges[0].rangeValue != NSRange(location: edge, length: 0) {
            container.navigatedBlockEdge = nil
        }
        rememberFindCaretBeforeChangingSelection(to: ranges)
        defer {
            if let entry = inlineEntry, selectedRanges.count != 1 || !entry.anchors(selectedRange()) {
                inlineEntry = nil
            }
        }
        guard let gesture = renderedBlockSelectionGesture, !hasMarkedText(),
              let container = markdownContainer, !container.sourceCodeMode,
              !container.isApplyingRendering, !container.isApplyingExternalUpdate, !container.isApplyingStructuredEdit,
              container.lastRenderedTextVersion == container.textVersion else {
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            return
        }
        let (original, byWord): (NSRange?, Bool) = switch gesture {
        case .keyboard(let selection, let byWord): (selection, byWord)
        case .pointer: (nil, false)
        }
        let proposed = ranges.map(\.rangeValue)
        let normalized = proposed.map { selectionIncludingRenderedBlocks($0, reversing: original, byWord: byWord) }
        if let original, original.length > 0, normalized.count == 1,
           let caret = normalized.first, caret.length == 0, hasBlockWritingEdge(at: caret.location),
           container.blockAtWritingEdge(caret.location) == original {
            container.navigatedBlockEdge = caret.location
        }
        guard proposed != normalized else {
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            return
        }
        var updated: [NSRange] = []
        for range in normalized.sorted(by: { $0.location < $1.location }) {
            if let last = updated.last, NSMaxRange(last) >= range.location {
                updated[updated.count - 1] = NSUnionRange(last, range)
            } else {
                updated.append(range)
            }
        }
        super.setSelectedRanges(updated.map { NSValue(range: $0) }, affinity: affinity, stillSelecting: stillSelecting)
    }

    /// Extend the source selection to match each visible block at its edges.
    /// Reversing a keyboard selection over an already-selected block drops it
    /// at once. Pointer tracking is based on the position of the pointer.
    private func selectionIncludingRenderedBlocks(
        _ range: NSRange,
        reversing original: NSRange?,
        byWord: Bool
    ) -> NSRange {
        if range.location != NSNotFound, let original, original.length > 0, let entry = inlineEntry,
           entry.anchors(original),
           range.location >= min(entry.inside, entry.outside), NSMaxRange(range) <= max(entry.inside, entry.outside) {
            return NSRange(location: entry.outside, length: 0)
        }
        guard range.location != NSNotFound, range.length > 0 else { return range }
        let lower = caretBoundary(near: range.location, forward: false)
        let upper = caretBoundary(near: NSMaxRange(range))
        let whole = NSRange(location: lower, length: upper - lower)
        if let original, let step = displayedInlineStep(in: whole, from: original, byWord: byWord) {
            if original.length == 0, step.location != original.location, NSMaxRange(step) != original.location {
                let anchor = original.location < step.location ? step.location : NSMaxRange(step)
                inlineEntry = InlineEntry(outside: original.location, inside: anchor, selecting: true, byWord: byWord)
            }
            return step
        }
        let adjusted = selectionRespectingCodePanels(whole, reversing: original)
        guard adjusted.length > 0 else { return adjusted }
        var start = adjusted.location
        var end = NSMaxRange(adjusted)
        if let block = renderedBlockRange(at: start), NSLocationInRange(start, block), start > block.location {
            if let original, NSMaxRange(original) == end, original.location <= block.location,
               end >= NSMaxRange(block) {
                start = NSMaxRange(block)
            } else {
                start = block.location
            }
        }
        if let block = renderedBlockRange(at: end - 1), end > block.location, end < NSMaxRange(block) {
            if let original, original.location == start, NSMaxRange(original) >= NSMaxRange(block),
               start <= block.location {
                end = block.location
            } else {
                end = NSMaxRange(block)
            }
        }
        return NSRange(location: start, length: end - start)
    }
}
