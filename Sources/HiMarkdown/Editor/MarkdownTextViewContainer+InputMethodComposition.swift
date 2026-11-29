import AppKit

extension MarkdownTextViewContainer {
    /// Accepts an in-progress input-method composition as typed before the app edits
    /// text itself, and tells the input method to drop its own composition state.
    /// AppKit unmarks the text view when an edit lands, but the input method keeps
    /// composing and would re-send the same letters with its next keystroke. The
    /// iOS editor commits first for the same reason.
    func commitInputMethodComposition() {
        guard textView.hasMarkedText() else { return }
        textView.inputContext?.discardMarkedText()
        textView.unmarkText()
    }
}
