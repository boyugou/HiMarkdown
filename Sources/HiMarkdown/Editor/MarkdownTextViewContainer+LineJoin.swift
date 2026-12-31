import AppKit
import EditorKit
import MarkdownCore

extension MarkdownTextViewContainer {
    /// Backspace at the start of a paragraph joins it to the text above.
    func joinLineToPrevious() -> Bool {
        joinLines { source, caret in
            MarkdownLineJoin.backwardDeletionEdit(
                blocks: currentParsedDocument(source: source).blocks, source: source, caretLocation: caret
            )
        }
    }

    /// Forward deletion at the end of a line joins the next one to it.
    func joinNextLine(onlyAcrossMarkup: Bool = false) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0 else { return false }
        let text = textView.string
        // Nothing can be joined there, and the key must not delete the hidden marker.
        if MarkdownLineJoin.protectsCalloutTitle(
            blocks: currentParsedDocument(source: text).blocks, source: text, caretLocation: selection.location
        ) { return true }
        return joinLines { source, caret in
            MarkdownLineJoin.forwardDeletionEdit(
                blocks: currentParsedDocument(source: source).blocks, source: source, caretLocation: caret,
                onlyAcrossMarkup: onlyAcrossMarkup
            )
        }
    }

    /// Control-K and its relatives delete the line break when the caret is at the end of a line.
    func deleteLineBreakAtCaret() -> Bool {
        guard !sourceCodeMode, let caret = singleSelectedRange(), caret.length == 0,
              caret.location < sourceTextStorage.length, sourceTextStorage.isSourceLineBreak(at: caret.location)
        else { return false }
        return handleRenderedBlockDeletion(forward: true)
            || moveAcrossSetextHeadingBoundary(forward: true)
            || joinNextLine()
    }

    /// Deleting a word or a line backward from the start of the text removes the marker in front
    /// of it like Backspace. The word before the marker is on another line.
    func removeBlockMarkerAtCaret() -> Bool {
        applyListMarkerBackspaceEdit() || applyQuoteOrHeadingMarkerBackspaceEdit()
    }

    /// Deletes or types over a selection of several lines. No marker of the line behind it stays
    /// in the text, and numbered items are numbered again.
    func replaceSelectedLines(in range: NSRange, with text: String, actionName: String? = nil) -> Bool {
        guard !isApplyingStructuredEdit, textView.formattedComposition == nil else { return false }
        return joinSelectedLines(in: range, with: text, actionName: actionName)
    }

    /// Native typing and a committed input-method replacement both start
    /// from the original lines, before the selection was temporarily hidden.
    func joinSelectedLines(in range: NSRange, with text: String, actionName: String? = nil) -> Bool {
        guard textView.isEditable, !textView.hasMarkedText(), !sourceCodeMode, !textView.isPerformingDrop,
              textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true,
              singleSelectedRange() == range, text.last?.isNewline != true else { return false }
        let source = textView.string
        guard let target = MarkdownLineJoin.replacementRange(
            for: range, blocks: currentParsedDocument(source: source).blocks, source: source
        ) else { return false }
        switch formattedSelection(in: target)?.replacing(with: text) {
        case .edit(let edit): applyRenumberedEdit(edit, actionName: actionName)
        case .select: return false
        case nil:
            applyRenumberedEdit(MarkdownBlockEdit(
                replacementRange: target, replacementString: text,
                selectedRangeAfterEdit: NSRange(location: target.location + text.utf16.count, length: 0)
            ), actionName: actionName)
        }
        return true
    }

    private func joinLines(_ makeEdit: (_ source: String, _ caret: Int) -> MarkdownBlockEdit?) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0,
              let edit = makeEdit(textView.string, selection.location) else { return false }
        applyRenumberedEdit(edit)
        return true
    }
}
