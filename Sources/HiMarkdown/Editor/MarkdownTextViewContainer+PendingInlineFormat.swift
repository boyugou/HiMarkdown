import AppKit

/// Formatting chosen with nothing selected applies to the next text typed.
/// The document stays unchanged until then. Source mode shows every character,
/// so it keeps inserting the delimiter pair directly.
extension MarkdownTextViewContainer {
    func holdInlineFormat(_ style: MarkdownInlineStyle) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange(), selection.length == 0 else { return false }
        let format: MarkdownPendingInlineFormat?
        if let pending = pendingInlineFormat, pending.version == textVersion,
           pending.format.caret == selection.location {
            format = pending.format.toggling(style)
        } else if let started = MarkdownPendingInlineFormat(
            style: style, text: textView.string, selection: selection
        ) {
            format = started
        } else {
            return false
        }
        hold(format)
        return true
    }

    /// Called after typed text settles. An input method's marked text has to
    /// be committed first. Returns true when the edit has been published.
    func encloseTextInPendingFormat() -> Bool {
        guard let pending = pendingInlineFormat, pending.version != textVersion else { return false }
        pendingInlineFormat = nil
        // Undo and Redo bring text back. Nobody typed it.
        guard textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true else { return false }
        let source = textView.string as NSString
        let typed = NSRange(location: pending.format.caret, length: source.length - pending.sourceLength)
        guard typed.length > 0, NSMaxRange(typed) <= source.length,
              singleSelectedRange() == NSRange(location: NSMaxRange(typed), length: 0) else { return false }
        switch pending.format.resolve(typed: source.substring(with: typed)) {
        case .enclose(let edit):
            apply(edit)
            return true
        case .wait(let moved):
            hold(moved)
            return false
        case .discard:
            return false
        }
    }

    /// Moving the caret without typing gives the format up.
    func releasePendingInlineFormatIfCaretMoved() {
        guard let pending = pendingInlineFormat, pending.version == textVersion,
              singleSelectedRange() != NSRange(location: pending.format.caret, length: 0) else { return }
        pendingInlineFormat = nil
    }

    private func hold(_ format: MarkdownPendingInlineFormat?) {
        pendingInlineFormat = format.map { ($0, textVersion, (textView.string as NSString).length) }
    }
}
