import EditorKit
import MarkdownCore
import UIKit

extension MarkdownEditorController {
    /// A nil plan leaves the proposed change to UIKit. Only the delegate
    /// applies a plan, after checking the IME and literal replacement guards.
    enum StructuredEdit {
        case block(MarkdownBlockEdit)
        case renumber(MarkdownBlockEdit)
        case inline(MarkdownInlineEdit)
        case delimiter(MarkdownPairedDelimiterTyping.Plan)
    }

    func structuredEdit(
        text: String,
        in source: String,
        range: NSRange,
        selection: NSRange,
        emphasisPair: MarkdownPairedDelimiterTyping.EmphasisPair?
    ) -> StructuredEdit? {
        if text == "\n" {
            return returnEdit(in: source, range: range, emphasisPair: emphasisPair)
        }
        if text.isEmpty, range.length == 1 {
            // Cut and deletion of a selection must leave adjacent markers intact.
            guard selection.length == 0 else { return nil }
            if selection.location == range.location {
                return forwardDeletionEdit(source: source, caret: selection).map(StructuredEdit.renumber)
            }
            let caret = NSRange(location: NSMaxRange(range), length: 0)
            if let plan = emphasisPair?.backspacePlan(in: source, selection: caret) {
                return .delimiter(plan)
            }
            return backwardDeletionEdit(source: source, caret: caret).map(StructuredEdit.renumber)
        }

        if text == "`" || text == "~", range == selection,
           let edit = MarkdownBlockEditor.codeFenceClosingEdit(
               text: source, selectedRange: range, marker: text, document: { self.parsedDocument(for: source) }
           ) {
            return .renumber(edit)
        }

        // Directional quotes take precedence over straight auto-pairs in prose.
        // Selections still wrap, and literal regions keep their ordinary input.
        if smartPunctuationEnabled, range.length == 0,
           let sub = SmartPunctuation.substitution(
               forTyped: text,
               in: source as NSString,
               at: range.location,
               preferEmDashes: preferEmDashes
           ),
           typingRegion(at: range.location) == nil {
            let start = range.location - sub.replaceLengthBeforeCaret
            let replaceRange = NSRange(location: start, length: sub.replaceLengthBeforeCaret)
            return .inline(MarkdownInlineEdit(
                replacementRange: replaceRange,
                replacementString: sub.replacement,
                selectedRangeAfterEdit: NSRange(location: start + sub.replacement.utf16.count, length: 0)
            ))
        }

        // Paired delimiters: insert a matching pair at the caret, wrap the
        // selection, or glide over an auto-inserted closer (`)`/`]`/`*`…).
        // Auto-pairing the emphasis characters inside math is suppressed
        // (LaTeX never uses `**`; the closer was an unwanted extra char).
        if MarkdownPairedDelimiterTyping.handles(text),
           !("*_".contains(text) && typingRegion(at: range.location) == .math),
           let plan = MarkdownPairedDelimiterTyping.plan(
               text: source,
               selectedRange: range,
               delimiter: text,
               emphasisPair: emphasisPair
           ) {
            return .delimiter(plan)
        }
        return emphasisPair?.whitespaceEdit(in: source, selection: range, whitespace: text).map(StructuredEdit.inline)
    }

    private func returnEdit(
        in source: String,
        range: NSRange,
        emphasisPair: MarkdownPairedDelimiterTyping.EmphasisPair?
    ) -> StructuredEdit? {
        // Leading front matter takes a literal newline, even on a YAML list item.
        if !locationIsInLeadingFrontMatter(range.location, in: source) {
            if let edit = MarkdownBlockEditor.returnEdit(text: source, selectedRange: range) {
                return .renumber(emphasisPair?.returnEdit(in: source, selection: range, applying: edit) ?? edit)
            }
            if let block = proseBlock(at: range.location, source: source) {
                if let edit = MarkdownSetextHeadingEdit.returnEdit(
                    in: source, heading: block, selection: range, inlineBreak: inlineParagraphBreak
                ) { return .block(edit) }
                if let edit = inlineParagraphBreak(in: range)
                    ?? MarkdownBlockEditor.paragraphBreakReturnEdit(text: source, selectedRange: range) {
                    return .block(emphasisPair?.returnEdit(in: source, selection: range, applying: edit) ?? edit)
                }
            }
        }
        return emphasisPair?.lineBreakEdit(in: source, selection: range).map(StructuredEdit.block)
    }

    // MARK: - Structured-edit helpers (macOS parity)

    /// Only paragraphs and headings take the paragraph-break Return.
    private func proseBlock(at location: Int, source: String) -> MarkdownBlock? {
        let ns = source as NSString
        guard location >= 0, location <= ns.length else { return nil }
        let probe = min(location, max(0, ns.length - 1))
        let lineRange = ns.lineRange(for: NSRange(location: probe, length: 0))
        if ns.substring(with: lineRange).drop(while: { $0 == " " || $0 == "\t" }).first == "|" {
            return nil
        }
        var prose: MarkdownBlock?
        for block in parseCache.current().document.blocks where NSLocationInRange(
            lineRange.location,
            block.sourceRange
        ) {
            switch block.kind {
            case .paragraph, .heading: prose = block
            case .blank: continue
            default: return nil
            }
        }
        return prose
    }

    func deleteSetextHeadingBoundary(in range: NSRange, source: String) -> Bool {
        let caret = textView.selectedRange
        guard caret.length == 0, range.length > 0,
              range.location == caret.location || NSMaxRange(range) == caret.location,
              let action = MarkdownSetextHeadingEdit.deletingBoundary(
                  at: caret.location, forward: range.location == caret.location, in: source,
                  parse: parseCache.current().asPrior, syntaxOptions: syntaxOptions
              ) else { return false }
        switch action {
        case .join(let edit):
            apply(edit)
        case .move(let destination):
            textView.selectedRange = NSRange(location: destination, length: 0)
        }
        return true
    }

    private func backwardDeletionEdit(source: String, caret: NSRange) -> MarkdownBlockEdit? {
        if let edit = MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(text: source, selectedRange: caret),
           !parseCache.current().document.overlapsLiteralSource(edit.replacementRange) {
            return edit
        }
        if typingRegion(at: caret.location) != .codeBlock,
           let pair = MarkdownInlineEditor.emptyPairDeletionEdit(text: source, selectedRange: caret, protectedSpans: {
               let parsed = self.parseCache.current()
               return parsed.document.spans + parsed.nestedEmphasis
           }) {
            return MarkdownBlockEdit(
                replacementRange: pair.replacementRange,
                replacementString: pair.replacementString,
                selectedRangeAfterEdit: pair.selectedRangeAfterEdit
            )
        }
        return markerBackspaceEdit(source: source, caret: caret) ?? MarkdownLineJoin.backwardDeletionEdit(
            blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location
        )
    }

    private func markerBackspaceEdit(source: String, caret: NSRange) -> MarkdownBlockEdit? {
        guard let edit = MarkdownBlockEditor.listMarkerBackspaceEdit(text: source, selectedRange: caret)
            ?? MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(text: source, selectedRange: caret),
            !parseCache.current().document.overlapsLiteralSource(edit.replacementRange) else { return nil }
        return edit
    }

    /// Nothing can be joined to the title of a callout, and its hidden marker must not be deleted.
    func protectsCalloutTitle(from deletion: NSRange, in source: String) -> Bool {
        let caret = textView.selectedRange
        guard caret.length == 0, deletion.location == caret.location else { return false }
        return MarkdownLineJoin.protectsCalloutTitle(
            blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location
        )
    }

    /// Deleting a word or a line at the edge of a line reaches into the next or the previous one.
    /// The marker between them is not a word: the lines are joined, or the marker is removed.
    func lineBoundaryDeletionEdit(source: String, deletion: NSRange) -> MarkdownBlockEdit? {
        let caret = textView.selectedRange
        guard caret.length == 0, deletion.length > 1 else { return nil }
        if deletion.location == caret.location {
            let removed = (source as NSString).substring(with: deletion)
            return MarkdownLineJoin.forwardDeletionEdit(
                blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location,
                onlyAcrossMarkup: removed.contains { !$0.isNewline }
            )
        }
        guard NSMaxRange(deletion) == caret.location else { return nil }
        return markerBackspaceEdit(source: source, caret: caret)
    }

    private func forwardDeletionEdit(source: String, caret: NSRange) -> MarkdownBlockEdit? {
        if typingRegion(at: caret.location) != .codeBlock,
           let pair = MarkdownInlineEditor.emptyPairForwardDeletionEdit(
               text: source,
               selectedRange: caret,
               protectedSpans: {
                   let parsed = self.parseCache.current()
                   return parsed.document.spans + parsed.nestedEmphasis
               }
           ) {
            return MarkdownBlockEdit(
                replacementRange: pair.replacementRange,
                replacementString: pair.replacementString,
                selectedRangeAfterEdit: pair.selectedRangeAfterEdit
            )
        }
        return MarkdownLineJoin.forwardDeletionEdit(
            blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location
        )
    }
}
