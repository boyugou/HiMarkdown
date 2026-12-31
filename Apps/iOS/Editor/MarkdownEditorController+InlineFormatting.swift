import EditorKit
import MarkdownCore
import UIKit

/// Keeps inline markup balanced while text around it changes.
extension MarkdownEditorController {
    // MARK: - Availability

    func allowsFormat(_ command: MarkdownFormatCommand) -> Bool {
        formatAvailability?.allows(command) == true
    }

    var formatAvailability: MarkdownFormatAvailability? {
        let parsed = parseCache.current()
        let editing = textView.textStorage.editedMask.contains(.editedCharacters)
        return MarkdownFormatAvailability(
            selection: textView.selectedRange,
            source: textView.textStorage.string as NSString,
            sourceOrderedBlocks: parsed.sourceOrderedBlocks,
            blockIndex: editing ? nil : parseCache.renderIndex?.blockIndex
        )
    }

    // MARK: - Formatting chosen before typing

    /// Bold on an empty line has nothing to enclose yet. Remember it and show
    /// the button as active, leaving the document unchanged.
    func holdInlineFormat(_ style: MarkdownInlineStyle) -> Bool {
        let selection = textView.selectedRange
        if let pending = pendingInlineFormat, selection == NSRange(location: pending.format.caret, length: 0),
           pending.revision == parseCache.characterRevision {
            setPendingInlineFormat(pending.format.toggling(style))
            return true
        }
        guard let format = MarkdownPendingInlineFormat(
            style: style, text: textView.textStorage.string, selection: selection
        ) else { return false }
        setPendingInlineFormat(format)
        return true
    }

    func setPendingInlineFormat(_ format: MarkdownPendingInlineFormat?) {
        guard format != nil || pendingInlineFormat != nil else { return }
        pendingInlineFormat = format.map {
            ($0, parseCache.characterRevision, textView.textStorage.length)
        }
        editingControls.refresh()
    }

    /// Called when typed text has settled, after any input method commits.
    /// Returns true when the edit has been enclosed and published.
    func encloseTextInPendingFormat() -> Bool {
        guard let pending = pendingInlineFormat, pending.revision != parseCache.characterRevision else { return false }
        let storage = textView.textStorage
        let typed = NSRange(location: pending.format.caret, length: storage.length - pending.sourceLength)
        let selection = textView.selectedRange
        // Undo and Redo bring text back. Nobody typed it.
        let isReplaying = textView.undoManager.map { $0.isUndoing || $0.isRedoing } ?? false
        guard !isReplaying, typed.length > 0, selection == NSRange(location: NSMaxRange(typed), length: 0),
              NSMaxRange(typed) <= storage.length else {
            setPendingInlineFormat(nil)
            return false
        }
        switch pending.format.resolve(typed: (storage.string as NSString).substring(with: typed)) {
        case .enclose(let edit):
            setPendingInlineFormat(nil)
            apply(edit)
            return true
        case .wait(let moved):
            setPendingInlineFormat(moved)
            return false
        case .discard:
            setPendingInlineFormat(nil)
            return false
        }
    }

    // MARK: - Edits across formatting boundaries

    /// The visible selection can start inside bold text and end outside it.
    /// Its hidden delimiters must stay paired after the text changes.
    func replaceFormattedSelection(in range: NSRange, with text: String) -> Bool {
        guard textView.markedTextRange == nil, textView.selectedRange == range else { return false }
        switch formattedSelection(in: range)?.replacing(with: text) {
        case .edit(let edit): apply(edit)
        case .select(let expanded): textView.selectedRange = expanded
        case nil: return false
        }
        return true
    }

    /// Deletes or types over a selection of several lines. No marker of the line behind it stays
    /// in the text, and numbered items are numbered again.
    func replaceSelectedLines(in range: NSRange, with text: String) -> Bool {
        guard textView.markedTextRange == nil, textView.selectedRange == range,
              text.last?.isNewline != true, !MarkdownPairedDelimiterTyping.handles(text),
              let target = MarkdownLineJoin.replacementRange(
                  for: range, blocks: parseCache.current().document.blocks, source: textView.textStorage.string
              ) else { return false }
        switch formattedSelection(in: target)?.replacing(with: text) {
        case .edit(let edit): applyRenumbering(edit)
        case .select: return false
        case nil:
            applyRenumbering(MarkdownBlockEdit(
                replacementRange: target, replacementString: text,
                selectedRangeAfterEdit: NSRange(location: target.location + text.utf16.count, length: 0)
            ))
        }
        return true
    }

    /// A deletion by a character, a word or a line, before the text view performs it.
    func deleteFormattedText(in range: NSRange) -> Bool {
        let caret = textView.selectedRange
        guard textView.markedTextRange == nil, caret.length == 0,
              caret.location == range.location || caret.location == NSMaxRange(range),
              let deletion = formattedSelection(in: range)?.deletion(fromCaretAt: caret.location) else { return false }
        if let edit = deletion.edit {
            apply(edit)
            setPendingInlineFormat(deletion.format)
        } else {
            textView.selectedRange = NSRange(location: deletion.caret, length: 0)
        }
        return true
    }

    /// An input method replaces the selection with marked text it goes on to
    /// revise. Repair the delimiters around one stand-in character first, then
    /// let the composition replace only that character.
    func prepareFormattedSelectionForComposition() {
        indentListItemCodeForComposition()
        let range = textView.selectedRange
        guard textView.markedTextRange == nil, range.length > 0 else { return }
        switch formattedSelection(in: range)?.replacing(with: "x") {
        case .edit(let edit): apply(edit)
        // Part of a code span cannot be replaced without its delimiters.
        case .select(let expanded): textView.selectedRange = expanded; return
        case nil: return
        }
        let caret = textView.selectedRange.location
        if caret > 0 { textView.selectedRange = NSRange(location: caret - 1, length: 1) }
    }

    /// Nothing is rendered until the composition ends, and behind a concealed
    /// marker such as `- ` its text would take the marker's size of nothing.
    func showComposedText() {
        let font = textView.typingAttributes[.font] as? UIFont
        guard font.map({ $0.pointSize <= 1 }) ?? true else { return }
        let paragraph = textView.typingAttributes[.paragraphStyle]
        textView.typingAttributes = renderer.bodyTypingAttributes
        textView.typingAttributes[.paragraphStyle] = paragraph
    }

    /// An address pasted over words makes a link of them at once, or gives the link they are in its address.
    func pasteLink(address: String) -> Bool {
        let range = textView.selectedRange
        let parsed = parseCache.current()
        guard textView.markedTextRange == nil, range.length > 0, allowsFormat(.link),
              !parsed.document.spans.contains(where: {
                  $0.kind == .code && MarkdownInlineCodeEdit.touches(range, span: $0)
              }) else { return false }
        if formattedSelection(in: range)?.replacing(with: address) != nil {
            let label = parseCache.textProjection().clipboardContent(in: [range]).text
            guard !label.isEmpty, !label.contains(where: \.isNewline) else { return false }
            return replaceFormattedSelection(
                in: range, with: MarkdownLinkPaste.link(plainLabel: label, address: address)
            )
        }
        let links = (parsed.document.spans + parsed.nestedLinks).filter {
            if case .link = $0.kind { return true }
            return false
        }
        guard let edit = MarkdownLinkPaste.edit(
            address: address, over: [range], in: textView.textStorage.string as NSString, links: links
        ) else { return false }
        let caret = NSRange(location: edit.caret, length: 0)
        if edit.replacements.isEmpty {
            textView.selectedRange = caret
        } else {
            applyInlineReplacements(edit.replacements, selectedAfter: caret)
        }
        return true
    }

    private func formattedSelection(in range: NSRange) -> MarkdownFormattedSelection? {
        guard range.length > 0, let context = inlineContext(for: range) else { return nil }
        return MarkdownFormattedSelection(
            document: context.document, selection: range, spans: context.spans, syntaxOptions: syntaxOptions
        )
    }

    /// Return inside formatted text ends the formatting on one line and
    /// resumes it on the next.
    func inlineParagraphBreak(in selection: NSRange, paragraphSeparator: String? = nil) -> MarkdownBlockEdit? {
        guard let context = inlineContext(for: selection) else { return nil }
        return MarkdownInlineParagraphSplit.edit(
            in: context.document, selection: selection, spans: context.spans, syntaxOptions: syntaxOptions,
            paragraphSeparator: paragraphSeparator
        )
    }

    private func inlineContext(for selection: NSRange) -> (document: ParsedMarkdown, spans: [MarkdownSpan])? {
        let parsed = parseCache.current()
        let end = NSMaxRange(selection)
        let spans = (parsed.document.spans + parsed.nestedEmphasis + parsed.nestedLinks).filter { span in
            let bounds = span.sourceRange.location...NSMaxRange(span.sourceRange)
            return bounds.contains(selection.location) || bounds.contains(end)
        }
        return spans.isEmpty ? nil : (parsed.document, spans)
    }

    /// Code is literal, so other styles do not apply inside it. Returns true
    /// when the command is already dealt with.
    func handleInlineCodeFormatting(_ style: MarkdownInlineStyle, in selection: NSRange) -> Bool {
        let code = parseCache.current().document.spans.filter {
            $0.kind == .code && MarkdownInlineCodeEdit.touches(selection, span: $0)
        }
        if style == .code, let span = code.first,
           MarkdownInlineCodeEdit.contains(selection, in: span.contentRange) || selection == span.sourceRange {
            apply(MarkdownInlineCodeEdit.unwrap(
                span, in: textView.textStorage.string as NSString, selection: selection
            ))
            return true
        }
        return !MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: code)
    }
}
