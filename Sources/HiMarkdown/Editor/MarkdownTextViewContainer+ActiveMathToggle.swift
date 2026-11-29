import Foundation

extension MarkdownTextViewContainer {
    /// Whether any `.mathBlock` is active in exactly one of the two snapshots —
    /// i.e. a math construct gained or lost caret focus. This is the transition
    /// that swaps a concealed equation image for an active source+preview (or the
    /// reverse) and shifts the surrounding layout, so it warrants a full repaint
    /// to avoid a stale image ghost (the concealed image and the active preview
    /// both visible). Typing inside an already-active block (active in both
    /// snapshots) is not a toggle and stays on the cheap partial-render path.
    func activeMathSetDidToggle(
        previousSnapshot: RenderSnapshot?,
        snapshot: RenderSnapshot,
        document: ParsedMarkdown?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) -> Bool {
        guard let blocks = sourceOrderedBlocks ?? document?.blocks else { return false }
        let before = Set(activeMathBlockRanges(blocks: blocks, activeRanges: previousSnapshot?.activeRanges ?? []).map(\.location))
        let after = Set(activeMathBlockRanges(blocks: blocks, activeRanges: snapshot.activeRanges).map(\.location))
        return before != after
    }

    /// Source ranges of math blocks touched by the union of the two snapshots'
    /// active ranges, used to dirty a non-adjacent preview on a selection move
    /// without scanning the whole document. Returns `nil` only when no block
    /// list is available; an empty array means "no active math".
    func activeMathPreviewCandidateRanges(
        previousSnapshot: RenderSnapshot?,
        snapshot: RenderSnapshot,
        document: ParsedMarkdown?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) -> [NSRange]? {
        guard let blocks = sourceOrderedBlocks ?? document?.blocks else { return nil }
        let activeRanges = (previousSnapshot?.activeRanges ?? []) + snapshot.activeRanges
        guard !activeRanges.isEmpty else { return [] }
        return activeMathBlockRanges(blocks: blocks, activeRanges: activeRanges)
    }

    /// Blocks whose caret enter/leave swaps a concealed/frozen image for an active
    /// source+preview: math `$$`, and `mermaid` / `math` fenced blocks. The
    /// transition shifts layout and must trigger the full-repaint anti-ghost path,
    /// or the old frozen diagram/equation stays painted under the active source
    /// (the "double render" overlap).
    private func blockTogglesActivePreview(_ block: MarkdownBlock) -> Bool {
        switch block.kind {
        case .mathBlock:
            return true
        case .fencedCodeBlock(let language):
            let lang = language?.lowercased()
            return lang == "mermaid" || lang == "math"
        default:
            return false
        }
    }

    private func activeMathBlockRanges(blocks: [MarkdownBlock], activeRanges: [NSRange]) -> [NSRange] {
        guard !activeRanges.isEmpty else { return [] }
        let lowerBound = activeRanges.map(\.location).min() ?? 0
        let upperBound = activeRanges.map(NSMaxRange).max() ?? 0
        var ranges: [NSRange] = []
        for block in blocks where blockTogglesActivePreview(block) {
            if block.sourceRange.location > upperBound { break }
            if NSMaxRange(block.sourceRange) < lowerBound { continue }
            if activeRanges.contains(where: { touchesCaret($0, in: block.sourceRange) }) {
                ranges.append(block.sourceRange)
            }
        }
        return ranges
    }

    /// Escape inside an active math block parks the caret just past the block,
    /// re-concealing it to the rendered equation — the same dismiss gesture
    /// the table cell editor offers, so the two structured surfaces agree.
    /// The caret lands AT the block's upper bound, which the half-open
    /// activeness test already counts as outside. Returns false (Escape keeps
    /// its default meaning) when the caret is not inside a math block or the
    /// rendered block model is stale.
    func exitActiveMathBlockOnEscape() -> Bool {
        guard !sourceCodeMode,
              lastRenderedContainsMathBlock,
              lastRenderedTextVersion == textVersion,
              let blocks = lastRenderedReparseBlocks,
              let selectedRange = singleSelectedRange(),
              selectedRange.length == 0 else {
            return false
        }

        for block in blocks where block.kind == .mathBlock {
            if block.sourceRange.location > selectedRange.location { break }
            if NSLocationInRange(selectedRange.location, block.sourceRange) {
                textView.setSelectedRange(NSRange(location: NSMaxRange(block.sourceRange), length: 0))
                return true
            }
        }
        return false
    }

    private func touchesCaret(_ active: NSRange, in block: NSRange) -> Bool {
        if active.length == 0 {
            // Must match the renderer's activeness test exactly
            // (`MarkupVisibilityPolicy.isRangeActive`, which is half-open and does
            // NOT count a caret at the block's upper bound as inside it). If this
            // counted the upper-bound caret as active but the renderer did not,
            // moving the caret from inside the math to just past it would swap the
            // live preview for the concealed equation image WITHOUT this reporting
            // a toggle — so the full repaint that clears the old preview never
            // fired and both the preview and the image stayed on screen (the math
            // "double render"). Half-open here keeps the two in agreement.
            return NSLocationInRange(active.location, block)
        }
        return NSIntersectionRange(active, block).length > 0
    }
}
