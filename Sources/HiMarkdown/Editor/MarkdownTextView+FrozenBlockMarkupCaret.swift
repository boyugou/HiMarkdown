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
        frozenBlockMarkupRange(at: characterIndex).map { caretBoundary(near: NSMaxRange($0)) }
    }

    func frozenBlockMarkupRange(at characterIndex: Int) -> NSRange? {
        guard let range = hiddenRange(.hiMarkdownFrozenBlockMarkup, at: characterIndex) else { return nil }
        guard let container = markdownContainer, container.lastRenderedTextVersion != container.textVersion
        else { return range }
        // Until the next render, a line that a command replaced carries the attribute on its text too.
        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: min(characterIndex, source.length), length: 0))
        let text = MarkdownBlockMarkerParser.inlineContentStart(in: source, line: line)
        return characterIndex < text ? NSIntersectionRange(range, NSRange(location: 0, length: text)) : nil
    }

    /// The stretch of characters around `characterIndex` that all carry `key`.
    func hiddenRange(_ key: NSAttributedString.Key, at characterIndex: Int) -> NSRange? {
        guard let textStorage, textStorage.length > 0 else { return nil }
        let clamped = min(max(0, characterIndex), textStorage.length - 1)
        // The longest effective range of an absent attribute runs to the nearest character that
        // has one, which makes AppKit fix the attributes of the whole stretch; look the
        // attribute up at the single index first.
        guard textStorage.attribute(key, at: clamped, effectiveRange: nil) != nil else { return nil }
        var range = NSRange(location: 0, length: 0)
        _ = textStorage.attribute(
            key,
            at: clamped,
            longestEffectiveRange: &range,
            in: NSRange(location: 0, length: textStorage.length)
        )
        return range
    }

    /// Snaps a resting zero-length caret out of a frozen block-marker run to
    /// the content start. Runs on selection changes (clicks, Home, up/down
    /// landings); leftward arrow movement avoids the forbidden positions
    /// itself (`moveCaret(forward:by:)`) so the snap never traps
    /// horizontal movement. Range selections and IME composition are left
    /// untouched. Returns true when it moved the caret.
    @discardableResult
    func normalizeFrozenBlockMarkupCaretIfNeeded() -> Bool {
        guard !isAdjustingCaretAcrossConcealedRuns, markdownContainer?.navigatedBlockEdge != selectedRange().location,
              selectedRange().length == 0, !hasMarkedText(),
              let redirectedLocation = codeFenceContentRedirect(forCharacterIndex: selectedRange().location)
              ?? frozenBlockMarkupCaretRedirect(forCharacterIndex: selectedRange().location)
        else {
            return false
        }
        return settleCaret(at: redirectedLocation)
    }
}
