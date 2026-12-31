import AppKit
import MarkdownRender

/// Text may replace formatted source, or start a paragraph just outside a
/// rendered block. The latter has an insertion position but no source yet.
enum MarkdownWritingTarget {
    case selection(MarkdownFormattedSelection)
    case paragraph(MarkdownBlockEdit)

    func replacing(with text: String) -> MarkdownFormattedSelection.Replacement? {
        switch self {
        case .selection(let formatting):
            return formatting.replacing(with: text)
        case .paragraph(let paragraph):
            guard !text.isEmpty else { return nil }
            let caret = paragraph.selectedRangeAfterEdit.location
            let offset = caret - paragraph.replacementRange.location
            let insertion = (paragraph.replacementString as NSString).replacingCharacters(
                in: NSRange(location: offset, length: 0), with: text
            )
            return .edit(MarkdownBlockEdit(
                replacementRange: paragraph.replacementRange, replacementString: insertion,
                selectedRangeAfterEdit: NSRange(location: caret + text.utf16.count, length: 0)
            ))
        }
    }
}

extension MarkdownTextViewContainer {
    func writingTarget(in range: NSRange) -> MarkdownWritingTarget? {
        if range.length > 0 { return formattedSelection(in: range).map(MarkdownWritingTarget.selection) }
        return writingParagraph(in: range).map(MarkdownWritingTarget.paragraph)
    }

    /// Run the same pairing and quote rules at the beginning of the new
    /// paragraph. A hyphen in the last cell must never join a dash typed here.
    func startParagraphWithPunctuation(_ typed: String, at selection: NSRange) -> Bool {
        guard let paragraph = writingParagraph(in: selection), singleSelectedRange() == selection else { return false }
        var insertion = typed
        var pair: MarkdownPairedDelimiterTyping.Plan?
        if UserDefaults.standard.bool(forKey: EditorPreferences.smartPunctuationKey),
           let smart = SmartPunctuation.substitution(forTyped: typed, in: "", at: 0) {
            insertion = smart.replacement
        } else if MarkdownPairedDelimiterTyping.handles(typed), EditorPreferences.autoPairDelimiters() {
            let source = (textView.string as NSString).replacingCharacters(
                in: selection,
                with: paragraph.replacementString
            )
            pair = MarkdownPairedDelimiterTyping.plan(
                text: source, selectedRange: paragraph.selectedRangeAfterEdit, delimiter: typed, emphasisPair: nil
            )
            insertion = pair?.edit.replacementString ?? typed
        }
        guard case .edit(let edit) = MarkdownWritingTarget.paragraph(paragraph).replacing(with: insertion)
        else { return false }
        applyWritingParagraph(edit, caret: pair?.edit.selectedRangeAfterEdit)
        pendingEmphasisPair = pair?.emphasisPair
        applyMarkdownRendering(preservingSelection: true)
        return true
    }

    /// Undo returns to the same side of a block even when the text alone
    /// cannot distinguish an unfinished marker from a new writing position.
    func applyWritingParagraph(_ edit: MarkdownBlockEdit, caret: NSRange? = nil) {
        applyStructuredReplacements(
            [(range: edit.replacementRange, replacement: edit.replacementString)],
            selectedRangeAfterEdit: caret ?? edit.selectedRangeAfterEdit, revealsSelectionAfterEdit: true
        )
    }

    /// At the start or end of the file there may be no neighboring paragraph
    /// to receive the caret. Keep navigation read-only. The first edit inserts
    /// the missing line breaks and the typed text in one undo group.
    func writingParagraph(in range: NSRange) -> MarkdownBlockEdit? {
        let length = sourceTextStorage.length
        guard length > 0, range.length == 0, range.location == 0 || range.location == length,
              !sourceCodeMode, !isApplyingStructuredEdit, !isApplyingExternalUpdate, !isApplyingRendering,
              navigatedBlockEdge == range.location || sourceTextStorage.attribute(
                  .hiMarkdownRenderedTable, at: min(range.location, length - 1), effectiveRange: nil
              ) != nil,
              textView.activeTableCellField == nil, textView.isEditable,
              textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true else { return nil }
        // A user can jump here before the render for a keystroke elsewhere.
        // Recheck the old block only when it is actually the writing target.
        if !textView.hasCurrentRenderedSource { applyMarkdownRendering(preservingSelection: true) }
        guard textView.hasCurrentRenderedSource else { return nil }
        let source = sourceTextStorage.string as NSString
        let table = textView.frozenTableBlock(containing: range.location)
        if range.location == source.length, let table {
            return MarkdownTableEditor.paragraphAfterTerminalTable(in: source, tableRange: table)
        }
        guard table != nil || (navigatedBlockEdge == range.location &&
            textView.hasGeneratedBlockLine(at: min(range.location, length - 1))) else { return nil }
        let newline = MarkdownLineEndingInference.inferredNewline(
            in: source, lineRange: source.lineRange(for: range), insertionLocation: range.location
        )
        if range.location == source.length {
            return MarkdownBlockEdit(
                replacementRange: range, replacementString: newline,
                selectedRangeAfterEdit: NSRange(location: range.location + newline.utf16.count, length: 0)
            )
        }
        return MarkdownBlockEdit(
            replacementRange: range, replacementString: newline + newline, selectedRangeAfterEdit: range
        )
    }
}
