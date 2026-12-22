import Foundation

extension MarkdownTextViewContainer {
    /// Records an edit whose range, before the edit, was `affectedRange`. `editApplied` is false for
    /// a structured edit that records first and applies the change after.
    func recordPendingSourceEdit(affectedRange: NSRange, editApplied: Bool = true) {
        reparseTracker.recordEdit(
            affectedRange: affectedRange,
            source: textView.string,
            parsed: MarkdownEditTracker.ParsedState(
                sourceOrderedBlocks: lastRenderedReparseBlocks,
                sourceLength: lastRenderedDocument.map { ($0.source as NSString).length },
                multiLineSpanRanges: lastRenderedMultiLineSpanRanges,
                sourceOrderedBlockIndex: lastRenderedBlockIndex
            ),
            sourceCodeMode: sourceCodeMode,
            editApplied: editApplied
        )
    }

    /// Forces the next render to reparse the whole document. Used for edits an
    /// incremental window can't represent — chiefly multi-line inserts (paste,
    /// drag-in, multi-line structured edits): the pre-edit affected range can't
    /// convey how many new lines appeared, so an incremental splice would drop
    /// the interior inserted lines. Multi-line inserts are not per-keystroke, so
    /// the full-reparse cost is acceptable.
    func recordPendingFullReparse() {
        reparseTracker.recordFullReparse()
    }

    /// True when inserted text introduces a fully-interior new line (two or more
    /// line breaks), which the incremental reparse window cannot represent — the
    /// planner only sees the pre-edit affected range, so an interior inserted
    /// line would be dropped from the spliced block list. A SINGLE line break
    /// (Return, list/quote continuation, hard break, line move/duplicate) splits
    /// one line into two adjacent lines the incremental splice already handles,
    /// so it does NOT force a full reparse — keeping per-keystroke editing fast.
    nonisolated static func insertSpansMultipleLines(_ text: String) -> Bool {
        var breaks = 0
        for character in text where character.isNewline {
            breaks += 1
            if breaks >= 2 { return true }
        }
        return false
    }

    /// Total line breaks in `text`, used to tell a net-line-adding multi-line
    /// insert (which needs a full reparse) from an in-place rewrite of lines a
    /// range already spans (which the incremental window covers).
    static func lineBreakCount(in text: String) -> Int {
        text.reduce(0) { $1.isNewline ? $0 + 1 : $0 }
    }

    /// Whether a structured edit needs a full-document reparse: a multi-line
    /// insert adds interior lines the incremental window (planned from the
    /// pre-edit affected range) can't represent. `rewritesExistingLinesInPlace`
    /// lets a caller assert the replacement only rewrites lines its range already
    /// spans (e.g. a table cell edit), so a same-or-fewer-line replacement —
    /// whose lines the window already covers — stays on the incremental path.
    static func multilineEditNeedsFullReparse(
        replacement: String,
        replacedText: String,
        rewritesExistingLinesInPlace: Bool
    ) -> Bool {
        guard insertSpansMultipleLines(replacement) else { return false }
        if rewritesExistingLinesInPlace, lineBreakCount(in: replacement) <= lineBreakCount(in: replacedText) {
            return false
        }
        return true
    }

    /// Keeps `pendingReparseRange` aligned with the live text. The range is
    /// consumed verbatim as a slice of the CURRENT text, but it can be recorded
    /// BEFORE the text changes again: multi-range structured edits record every
    /// window up front and then apply replacements one by one, and rapid
    /// keystrokes in different paragraphs accumulate windows across edits. Any
    /// edit below an already-recorded window shifts the text it described, so
    /// the storage-edit tracker calls this for every character mutation,
    /// translating the stored union into the post-edit coordinate space.
    ///
    /// - Parameters:
    ///   - editedRange: the edited range in POST-edit coordinates (as reported
    ///     by `NSTextStorageDelegate.didProcessEditing`).
    ///   - delta: the edit's net length change.
    func remapPendingReparseRange(forEditedRange editedRange: NSRange, delta: Int) {
        // The last render's selection is in the coordinates of the text it rendered; carry it
        // through this edit so a render window computed from it lands on the lines it described.
        if let rendered = lastRenderedSnapshot {
            lastRenderedSnapshot = rendered.remappingRanges {
                Self.remapped($0, throughEditOf: editedRange, delta: delta)
            }
        }
        currentMultiLineSpanRanges = currentMultiLineSpanRanges.map {
            Self.remapped($0, throughEditOf: editedRange, delta: delta)
        }
        reparseTracker.remap(forEditedRange: editedRange, delta: delta)
    }

    /// `range` (in the text before an edit) expressed in the text after it; see
    /// `MarkdownEditTracker.remapped`.
    static func remapped(_ range: NSRange, throughEditOf editedRange: NSRange, delta: Int) -> NSRange {
        MarkdownEditTracker.remapped(range, throughEditOf: editedRange, delta: delta)
    }

    func consumePendingReparseRange() {
        reparseTracker.consume()
    }

    func clearRenderInvalidationState() {
        reparseTracker.clear()
    }
}
