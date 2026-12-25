import AppKit
import MarkdownCore
import MarkdownRender

/// One rendered piece of a partial render: the attributes the renderer produced for `window`
/// (the rest of `attributed` is unstyled), or for the whole document when `window` is nil.
struct RenderedWindow {
    let window: NSRange?
    let attributed: NSAttributedString
}

extension MarkdownTextViewContainer {
    /// Two windows closer than this (UTF-16 units) are rendered as one: restyling the text
    /// between them costs less than a second render pass.
    static let renderWindowMergeGap = 4096

    /// The disjoint windows a partial render restyles, applies, and invalidates; nil when the
    /// whole document must be rendered. The caret's old and new paragraphs (and the edit's
    /// paragraph) stay separate pieces when they are far apart: a single range spanning them
    /// would restyle, re-apply, and re-lay-out everything between, so a far caret jump cost
    /// grew with its distance.
    ///
    /// Render, apply, and every invalidation use this one list, so they cannot disagree about
    /// what was restyled: the renderer leaves text outside its window unstyled, and applying a
    /// window that was not rendered would strip its attributes. Every precondition of the
    /// render and of the apply is checked here for that reason.
    ///
    /// `dependents` are the places elsewhere in the text that a text edit restyles.
    func partialRenderWindows(
        previousSnapshot: RenderSnapshot?,
        snapshot: RenderSnapshot,
        expansionDocument: ParsedMarkdown? = nil,
        expansionBlocks: [MarkdownBlock]? = nil,
        dependents: [NSRange] = []
    ) -> [NSRange]? {
        guard let previousSnapshot,
              !snapshot.sourceCodeMode,
              previousSnapshot.width == snapshot.width,
              previousSnapshot.imageBaseURL == snapshot.imageBaseURL,
              previousSnapshot.renderSettings == snapshot.renderSettings,
              previousSnapshot.syntaxOptions == snapshot.syntaxOptions,
              previousSnapshot.sourceCodeMode == snapshot.sourceCodeMode,
              previousSnapshot.focusMode == snapshot.focusMode,
              previousSnapshot.activeLineHighlight == snapshot.activeLineHighlight else {
            return nil
        }
        let source = snapshot.text as NSString
        let fullRange = NSRange(location: 0, length: source.length)
        guard textView.textStorage?.length == fullRange.length else { return nil }

        // An empty focus target disables dimming throughout the document.
        if snapshot.focusMode, previousSnapshot.focusRanges.isEmpty != snapshot.focusRanges.isEmpty { return nil }
        var pieces: [NSRange] = []
        var activeRanges = previousSnapshot.activeRanges + snapshot.activeRanges
        if let pendingReparseRange {
            // A text edit: the reparsed paragraphs, plus the active paragraphs below.
            guard !snapshot.focusMode else { return nil }
            let pending = pendingReparseRange.clamped(to: fullRange)
            guard pending.length < fullRange.length else { return nil }
            pieces.append(MarkdownRenderRange.paragraphsAffectedByHardBreakEdit(pending, in: source))
            pieces.append(MarkdownRenderRange.linesStyled(
                withEditOf: pending, in: source, orderedBlocks: expansionBlocks ?? []
            ))
            pieces += dependents.map { source.paragraphRange(for: $0.clamped(to: fullRange)) }
            // Quote rows are separate parser blocks. An edit in a lower cell must also refresh
            // the grid on the first row, and one that ends the table every row it had.
            if let expansionBlocks {
                pieces += renderer.quotedTableRows(
                    besideEditIn: source.paragraphRange(for: pending),
                    orderedBlocks: expansionBlocks,
                    source: source
                ).map { source.paragraphRange(for: $0.clamped(to: fullRange)) }
                let text = MarkdownRenderRange.linesSharingDirection(
                    withEditOf: source.paragraphRange(for: pending), orderedBlocks: expansionBlocks, source: source
                )
                if snapshot.renderSettings.isRightToLeftInterface
                    || MarkdownWritingDirection.containsRightToLeftText(source, in: text)
                    || hasOwnWritingDirection(in: text) {
                    pieces.append(text)
                }
            }
            // A TOC displays titles and stores jump offsets from the entire
            // document, including headings outside the edited paragraph.
            if let expansionDocument {
                for block in expansionDocument.blocks where block.kind == .tableOfContents {
                    pieces.append(block.sourceRange)
                }
            }
            // An unchanged selection away from the edit needs no restyle.
            if previousSnapshot.activeRanges == snapshot.activeRanges {
                activeRanges = snapshot.activeRanges.filter {
                    let range = $0.clamped(to: fullRange)
                    return range.location <= NSMaxRange(pending) && pending.location <= NSMaxRange(range)
                }
            }
        } else {
            // A selection-only change: only the old and new active paragraphs differ.
            guard !isCanvasMagnified, lastRenderedTextVersion == textVersion else { return nil }
        }
        if previousSnapshot.tableFocusRange != snapshot.tableFocusRange {
            activeRanges += [previousSnapshot.tableFocusRange, snapshot.tableFocusRange].compactMap { $0 }
        }
        // Both the previous and the current active paragraphs: the old one must re-conceal and
        // the new one reveal, or a span revealed at the old caret stays revealed.
        for activeRange in activeRanges {
            pieces.append(renderExpansionRange(
                for: activeRange.clamped(to: fullRange),
                source: source,
                fullRange: fullRange,
                document: expansionDocument,
                sourceOrderedBlocks: expansionBlocks
            ))
        }

        let windows = Self.coalescedWindows(pieces, gap: Self.renderWindowMergeGap)
        // Covering the whole document is no win over replacing it.
        guard windows.reduce(0, { $0 + $1.length }) < fullRange.length else { return nil }
        return windows
    }

    /// Whether some line in `range` was laid out in a direction of its own.
    private func hasOwnWritingDirection(in range: NSRange) -> Bool {
        var found = false
        textView.textStorage?.enumerateAttribute(.paragraphStyle, in: range) { value, _, stop in
            guard let style = value as? NSParagraphStyle, style.baseWritingDirection != .natural else { return }
            found = true
            stop.pointee = true
        }
        return found
    }

    /// Whether `windows` are small enough to render one by one. Windows covering nearly the
    /// whole document are cheaper to render once, over everything; they are still applied
    /// window by window, so unrelated storage attributes are not rewritten.
    func rendersWindowsIndividually(_ windows: [NSRange], sourceLength: Int) -> Bool {
        windows.reduce(0) { $0 + $1.length } < sourceLength - 32
    }

    static func coalescedWindows(_ ranges: [NSRange], gap: Int) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) + gap {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }
}
