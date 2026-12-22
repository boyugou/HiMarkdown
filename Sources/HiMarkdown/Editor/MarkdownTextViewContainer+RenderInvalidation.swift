import Foundation

extension MarkdownTextViewContainer {
    /// Records an edit whose range, before the edit, was `affectedRange`. `editApplied` is false for
    /// a structured edit that records first and applies the change after. `reachesOtherLines` marks
    /// one that inserts several lines or removes a delimiter; see `MarkdownEditTracker.recordEdit`.
    func recordPendingSourceEdit(affectedRange: NSRange, editApplied: Bool = true, reachesOtherLines: Bool = false) {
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
            editApplied: editApplied,
            reachesOtherLines: reachesOtherLines
        )
    }

    /// True when inserted text has a whole line of its own (two or more line breaks). The lines at
    /// its two ends do not show that line, so the edit reaches other lines. A SINGLE line break
    /// (Return, list or quote continuation, hard break) splits one line into two that both do.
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

    /// Whether a structured edit inserts lines that the lines at its ends do not show.
    /// `rewritesExistingLinesInPlace` lets a caller assert the replacement only rewrites lines its
    /// range already spans (e.g. a table cell edit), so a same-or-fewer-line replacement adds none.
    static func multilineEditReachesOtherLines(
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
