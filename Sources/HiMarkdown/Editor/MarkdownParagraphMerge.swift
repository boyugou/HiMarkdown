import AppKit
import EditorKit
import MarkdownCore

extension MarkdownTextViewContainer {
    /// Backspace at the start of a prose paragraph that follows another prose
    /// paragraph across a blank line removes the blank-line separator in one
    /// press, merging the paragraph onto the previous one — the inverse of the
    /// paragraph-break Return (`applyParagraphBreakReturnEdit`). Restricted to
    /// rendered mode and a paragraph-to-paragraph boundary; reads the last
    /// rendered parse so it stays off the re-parse path on a key press, and only
    /// acts when that parse still matches the current text. Returns false in
    /// every other case so the caller falls through to default per-character
    /// deletion.
    func applyParagraphMergeBackwardDeletionEdit() -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              selectedRange.length == 0,
              let document = lastRenderedDocument,
              document.source.isLiterallyEqual(to: textView.string),
              let edit = MarkdownParagraphMerge.backwardDeletionEdit(
                  blocks: document.blocks,
                  source: textView.string,
                  caretLocation: selectedRange.location
              ) else {
            return false
        }

        apply(edit)
        return true
    }

    /// Forward-delete twin of `applyParagraphMergeBackwardDeletionEdit`: at a
    /// paragraph's end, one press removes the blank-line separator below.
    /// Same gates — rendered mode, fresh parse, prose-to-prose boundary only.
    func applyParagraphMergeForwardDeletionEdit() -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              selectedRange.length == 0,
              let document = lastRenderedDocument,
              document.source.isLiterallyEqual(to: textView.string),
              let edit = MarkdownParagraphMerge.forwardDeletionEdit(
                  blocks: document.blocks,
                  source: textView.string,
                  caretLocation: selectedRange.location
              ) else {
            return false
        }

        apply(edit)
        return true
    }
}
