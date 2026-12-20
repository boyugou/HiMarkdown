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
        let before = Set(
            activeMathBlockRanges(blocks: blocks, activeRanges: previousSnapshot?.activeRanges ?? [])
                .map(\.location)
        )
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
        let policy = MarkupVisibilityPolicy(activeRanges: activeRanges)
        var ranges: [NSRange] = []
        for block in blocks where blockTogglesActivePreview(block) {
            if block.sourceRange.location > upperBound { break }
            if NSMaxRange(block.sourceRange) < lowerBound { continue }
            let isActive = block.kind == .mathBlock
                ? policy.isDisplayMathEditing(block.sourceRange)
                : policy.isRangeActive(block.sourceRange)
            if isActive {
                ranges.append(block.sourceRange)
            }
        }
        return ranges
    }

    func applyClosingDisplayMathDollar(replacing replacementRange: NSRange) -> Bool {
        guard !sourceCodeMode, !isApplyingStructuredEdit, let selection = singleSelectedRange() else { return false }
        let range = replacementRange.location == NSNotFound ? selection : replacementRange
        guard range == selection else { return false }
        let source = textView.string
        guard let edit = MarkdownBlockEditor.displayMathClosingDollarEdit(
            text: source,
            selectedRange: range,
            document: {
                self.currentParsedDocument(source: source)
            }
        ) else { return false }
        apply(edit)
        return true
    }

    /// Escape leaves a closed equation at an editable point on the next line.
    /// Reuse its existing terminator, or add one if the equation ends the file.
    func exitActiveMathBlockOnEscape() -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(), selectedRange.length == 0 else { return false }
        let source = textView.string
        let lastKnownMath = lastRenderedTextVersion == textVersion && lastRenderedContainsMathBlock
        guard lastKnownMath || (lastRenderedTextVersion != textVersion && source.contains("$$")) else { return false }
        let policy = MarkupVisibilityPolicy(activeRanges: [selectedRange])
        guard let closing = currentParsedDocument(source: source).blocks.first(where: {
            $0.kind == .mathBlock && $0.trailingMarkupRange != nil && policy.isDisplayMathEditing($0.sourceRange)
        })?.trailingMarkupRange else { return false }
        let edit = MarkdownBlockEditor.exitClosedDisplayMathEdit(in: source as NSString, closingRange: closing)
        if edit.replacementString.isEmpty {
            textView.setSelectedRange(edit.selectedRangeAfterEdit)
        } else {
            apply(edit, actionName: "Finish Block")
        }
        return true
    }
}
