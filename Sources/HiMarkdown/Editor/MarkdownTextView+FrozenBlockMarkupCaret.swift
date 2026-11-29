import AppKit
import MarkdownRender

extension MarkdownTextView {
    /// The caret location a position inside a frozen block-marker run redirects
    /// to: the run's end, which is the content start (heading text after `# `,
    /// item text after a bullet/checkbox, quote text after the `> ` run).
    ///
    /// A frozen marker run never reveals — it renders at near-zero width with
    /// the glyph (heading style, bullet, checkbox, quote bar) as the visual
    /// identity — so a caret inside the run occupies the same pixel position
    /// as one at the content start while typing there rewrites the marker
    /// (`x# Heading` silently demotes the heading). Returns nil when
    /// `characterIndex` is not inside such a run.
    func frozenBlockMarkupCaretRedirect(forCharacterIndex characterIndex: Int) -> Int? {
        guard let textStorage, textStorage.length > 0 else { return nil }
        let clamped = min(max(0, characterIndex), textStorage.length - 1)
        // The longest effective range of an absent attribute runs to the nearest character that
        // has one, which makes AppKit fix the attributes of the whole stretch; look the
        // attribute up at the single index first.
        guard textStorage.attribute(.hiMarkdownFrozenBlockMarkup, at: clamped, effectiveRange: nil) != nil else {
            return nil
        }
        var effectiveRange = NSRange(location: 0, length: 0)
        _ = textStorage.attribute(
            .hiMarkdownFrozenBlockMarkup,
            at: clamped,
            longestEffectiveRange: &effectiveRange,
            in: NSRange(location: 0, length: textStorage.length)
        )
        return min(NSMaxRange(effectiveRange), textStorage.length)
    }

    /// Snaps a resting zero-length caret out of a frozen block-marker run to
    /// the content start. Runs on selection changes (clicks, Home, up/down
    /// landings); leftward arrow movement avoids the forbidden positions
    /// itself (`stepBeforeFrozenBlockMarkupIfNeeded`) so the snap never traps
    /// horizontal movement. Range selections and IME composition are left
    /// untouched. Returns true when it moved the caret.
    @discardableResult
    func normalizeFrozenBlockMarkupCaretIfNeeded() -> Bool {
        guard !isAdjustingCaretAcrossConcealedRuns,
              selectedRange().length == 0, !hasMarkedText(),
              let redirectedLocation = frozenBlockMarkupCaretRedirect(forCharacterIndex: selectedRange().location),
              redirectedLocation != selectedRange().location else {
            return false
        }
        setSelectedRange(NSRange(location: redirectedLocation, length: 0))
        return true
    }

    /// Backward movement that ends at the start of a frozen block-marker run
    /// would park the caret at a position the selection normalizer immediately
    /// snaps back to the content start — trapping left-arrow at the marker.
    /// The marker is zero-width, so the first visually distinct position to
    /// its left is one step further: across the preceding newline onto the
    /// previous line's end (for a line-start marker), or onto the indentation
    /// (for a nested item's marker). Any concealed run ending there is then
    /// skipped as usual.
    func stepBeforeFrozenBlockMarkupIfNeeded() {
        guard let textStorage, selectedRange().length == 0, !hasMarkedText() else { return }
        let location = selectedRange().location
        guard location > 0, location < textStorage.length,
              textStorage.attribute(.hiMarkdownFrozenBlockMarkup, at: location, effectiveRange: nil) != nil,
              textStorage.attribute(.hiMarkdownFrozenBlockMarkup, at: location - 1, effectiveRange: nil) == nil else {
            return
        }
        setSelectedRange(NSRange(location: location - 1, length: 0))
        skipConcealedMarkup(forward: false)
    }
}
