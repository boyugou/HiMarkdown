import AppKit
import MarkdownCore
import MarkdownRender

extension MarkdownTextView {
    /// At a folded edge, two source positions share a writing position.
    /// A key can reveal the interior one, but reversing that gesture must
    /// recover the original one even after the markers have become visible.
    struct InlineEntry {
        let outside: Int
        let inside: Int
        let selecting: Bool
        let byWord: Bool

        func anchors(_ range: NSRange) -> Bool {
            selecting == (range.length > 0) && (outside < inside ? range.location : NSMaxRange(range)) == inside
        }

        func returnsThroughMarker(to caret: Int) -> Bool {
            outside < inside ? outside <= caret && caret < inside : inside < caret && caret <= outside
        }
    }

    /// A paragraph jump can leave the address under the next keystroke
    /// until the scheduled render runs. Only settle a change in visibility.
    func settleInlineMarkupBeforeCommand(byWord: Bool) {
        guard let editor = markdownContainer, !editor.sourceCodeMode, !hasMarkedText(),
              !editor.isApplyingRendering, !editor.isApplyingExternalUpdate, !editor.isApplyingStructuredEdit,
              editor.lastRenderedTextVersion == editor.textVersion,
              let previous = editor.lastRenderedSnapshot?.activeRanges, previous.count == 1,
              let caret = editor.singleSelectedRange(), caret.length == 0, previous[0] != caret,
              let spans = editor.lastRenderedSourceOrderedSpans, !spans.isEmpty,
              let index = editor.lastRenderedSpanIndex else { return }

        // A word command can cross the gap beside a link in one step.
        let start = byWord ? inlineWordEdge(from: caret.location, forward: false) : caret.location
        let end = byWord ? inlineWordEdge(from: caret.location, forward: true) : caret.location
        let nearby = index.candidateIndices(touching: NSRange(location: start, length: end - start))
        guard !nearby.isEmpty else { return }
        let before = MarkupVisibilityPolicy(activeRanges: previous).resolvingInlineCaret(in: spans, using: index)
        let after = MarkupVisibilityPolicy(activeRanges: [caret]).resolvingInlineCaret(in: spans, using: index)
        for span in spans[nearby] where after.revealClass(for: span) == .localReveal {
            guard NSMaxRange(span.sourceRange) >= start,
                  before.visibility(for: span, in: string) != after.visibility(for: span, in: string) else { continue }
            editor.applyMarkdownRendering(preservingSelection: true)
            return
        }
    }

    /// A step over the space next to a formatted word stays in prose.
    /// The next step enters the word. Use the same edge for destructive edits.
    func foldedSpan(beside caret: Int, forward: Bool, includingAttachments: Bool = false) -> MarkdownSpan? {
        guard isConcealedMarkup(at: forward ? caret : caret - 1),
              let editor = markdownContainer, !editor.sourceCodeMode,
              // The view still hides the delimiter after an adjacent space is
              // erased. The selection context resolves against the live text.
              let (_, spans) = editor.inlineSelectionContext(for: NSRange(location: caret, length: 0))
        else { return nil }
        return spans.first { span in
            let edge = forward ? span.sourceRange.location : NSMaxRange(span.sourceRange)
            guard caret == edge else { return false }
            switch span.kind {
            case .image, .inlineMath: return includingAttachments
            default: return MarkupVisibilityPolicy.hasEditableBody(span)
            }
        }
    }

    /// AppKit's one-character selection or deletion includes a literal
    /// delimiter. Start at the first visible grapheme, even inside a nested
    /// span. The inner boundary is also the caret after a replacement.
    func displayedInlineStep(in proposed: NSRange, from original: NSRange, byWord: Bool = false) -> NSRange? {
        let forward: Bool
        if proposed.location == original.location, NSMaxRange(proposed) > NSMaxRange(original) {
            forward = true
        } else if NSMaxRange(proposed) == NSMaxRange(original), proposed.location < original.location {
            forward = false
        } else { return nil }
        let edge = forward ? NSMaxRange(original) : original.location
        let target = forward ? NSMaxRange(proposed) : proposed.location
        if byWord, let step = foldedWord(from: edge, forward: forward) {
            if original.length == 0 { return step.selection }
            return NSUnionRange(original, NSRange(location: step.caret, length: 0))
        }
        guard let body = foldedSpan(beside: edge, forward: forward)?.contentRange,
              forward ? target <= body.location : target >= NSMaxRange(body) else { return nil }

        var index = forward ? body.location : NSMaxRange(body) - 1
        while NSLocationInRange(index, body), let hidden = concealedMarkupRun(at: index) {
            index = forward ? NSMaxRange(hidden) : hidden.location - 1
        }
        guard NSLocationInRange(index, body) else { return nil }
        let character = (string as NSString).rangeOfComposedCharacterSequence(at: index)
        guard NSIntersectionRange(character, body) == character else { return nil }
        return original.length == 0 ? character : NSUnionRange(original, character)
    }

    private func inlineWordEdge(from caret: Int, forward: Bool) -> Int {
        let source = string as NSString
        var edge = caret
        while forward ? edge < source.length : edge > 0 {
            let unit = source.character(at: forward ? edge : edge - 1)
            guard let scalar = UnicodeScalar(unit), CharacterSet.whitespaces.contains(scalar) else { break }
            edge += forward ? 1 : -1
        }
        return edge
    }

    /// Use the same visible word for Option-arrows, selection and deletion.
    /// A complete step can stay in prose outside the markers. A selection
    /// beginning against the text must leave the address intact for typing.
    func foldedWord(from caret: Int, forward: Bool) -> (caret: Int, selection: NSRange, returnEdge: Int?)? {
        guard let editor = markdownContainer, !editor.sourceCodeMode, !hasMarkedText() else { return nil }
        let edge = inlineWordEdge(from: caret, forward: forward)
        guard let span = foldedSpan(beside: edge, forward: forward, includingAttachments: true),
              let word = editor.displayedWord(beside: caret, forward: forward) else { return nil }
        if !MarkupVisibilityPolicy.hasEditableBody(span) {
            // A picture or formula has no label. Include the entire source
            // that a word deletion from the same gap would remove.
            guard NSIntersectionRange(word, span.sourceRange) == span.sourceRange else { return nil }
            return (forward ? NSMaxRange(word) : word.location, word, nil)
        }
        let body = span.contentRange
        var start = body.location
        var end = NSMaxRange(body)
        while start < end, let run = concealedMarkupRun(at: start) { start = NSMaxRange(run) }
        while end > start, let run = concealedMarkupRun(at: end - 1) { end = run.location }
        guard start < end else { return nil }
        let visible = NSRange(location: start, length: end - start)
        let selection = NSIntersectionRange(visible, word)
        guard selection.length > 0 else { return nil }
        let target = selection == visible ? span.sourceRange : selection
        let landing = forward ? NSMaxRange(target) : target.location
        let throughGap = NSRange(location: min(caret, landing), length: abs(caret - landing))
        return (landing, edge == caret ? selection : throughGap, selection == visible ? nil : edge)
    }
}
